import 'dart:async';
import 'dart:io';

import '../pairing/credentials.dart';
import 'pin.dart';
import 'signaling_exception.dart';
import 'signaling_message.dart';

/// Something that happened on the camera's signaling server.
sealed class SignalingServerEvent {
  const SignalingServerEvent();
}

/// A monitor authenticated. The camera can now create the offer.
final class PeerConnected extends SignalingServerEvent {
  const PeerConnected(
    this.name, {
    this.monitorId = '',
    this.newlyPaired = false,
  });

  /// Name the monitor sent in its [HelloMessage].
  final String name;

  /// The monitor's device id.
  final String monitorId;

  /// Whether this monitor just paired with the PIN (and was saved), instead
  /// of coming back with a proof.
  final bool newlyPaired;
}

/// The authenticated monitor sent an offer, answer, candidate or bye.
final class PeerMessage extends SignalingServerEvent {
  const PeerMessage(this.message);

  final SignalingMessage message;
}

/// The authenticated monitor went away.
final class PeerDisconnected extends SignalingServerEvent {
  const PeerDisconnected(this.reason);

  final SignalingDisconnectReason reason;
}

/// The monitors a camera has paired with, and their secrets.
///
/// Calls are synchronous so the handshake never waits on storage; an
/// implementation that persists should save in the background.
abstract interface class PairedMonitors {
  /// The secret shared with [monitorId], or null if it is not paired.
  List<int>? secretFor(String monitorId);

  /// Pairs [monitorId] (or pairs it again) and returns its new secret.
  List<int> pair(String monitorId, String name);
}

/// [PairedMonitors] kept in memory only, forgotten when the camera closes.
class InMemoryPairedMonitors implements PairedMonitors {
  final Map<String, List<int>> _secrets = {};

  @override
  List<int>? secretFor(String monitorId) => _secrets[monitorId];

  @override
  List<int> pair(String monitorId, String name) =>
      _secrets[monitorId] = generateSecret();

  /// Forgets [monitorId].
  void forget(String monitorId) => _secrets.remove(monitorId);
}

/// WebSocket signaling server that runs on the camera.
///
/// A new monitor pairs with the PIN; a paired monitor comes back with a proof
/// made with its secret, so the PIN can change every time the camera opens.
///
/// Only one monitor is active at a time (v1). A monitor that authenticates
/// replaces the current one, so a monitor whose connection silently died
/// can always reconnect, even before the camera notices the old socket is
/// gone.
///
/// Listen to [events] before calling [start].
class SignalingServer {
  SignalingServer({
    required this.pin,
    required this.cameraName,
    String? cameraId,
    PairedMonitors? pairedMonitors,
    PinAttemptGuard? guard,
    this.authTimeout = const Duration(seconds: 10),
    this.pingInterval = const Duration(seconds: 5),
    this.maxMessageLength = 64 * 1024,
    this.maxPendingConnections = 4,
  }) : cameraId = cameraId ?? generateDeviceId(),
       pairedMonitors = pairedMonitors ?? InMemoryPairedMonitors(),
       guard = guard ?? PinAttemptGuard() {
    if (!isValidPinFormat(pin)) {
      throw ArgumentError.value(pin, 'pin', 'must be $pinLength digits');
    }
  }

  /// The PIN shown on the camera screen.
  final String pin;

  /// Name shown on the monitor, e.g. "Quarto do bebê".
  final String cameraName;

  /// Stable id of this camera, sent in the [ChallengeMessage].
  final String cameraId;

  /// Who can come back without the PIN.
  final PairedMonitors pairedMonitors;

  final PinAttemptGuard guard;

  /// How long a new connection has to send a valid [HelloMessage].
  final Duration authTimeout;

  /// WebSocket ping interval. A peer that misses a pong is dropped and
  /// reported as [SignalingDisconnectReason.connectionLost].
  final Duration? pingInterval;

  /// Longest text frame accepted, in UTF-16 code units. SDPs are a few KB.
  final int maxMessageLength;

  /// Connections still waiting to authenticate. Extra ones get HTTP 503.
  final int maxPendingConnections;

  final _events = StreamController<SignalingServerEvent>.broadcast();
  final _pending = <_Connection>{};
  HttpServer? _http;
  _Connection? _peer;

  /// Everything that happens with the monitor.
  Stream<SignalingServerEvent> get events => _events.stream;

  bool get isRunning => _http != null;

  /// The port the server listens on. Valid after [start].
  int get port {
    final http = _http;
    if (http == null) throw StateError('Server is not running');
    return http.port;
  }

  /// Whether a monitor is authenticated right now.
  bool get hasPeer => _peer != null;

  /// Name of the authenticated monitor, if any.
  String? get peerName => _peer?.name;

  /// Device id of the authenticated monitor, if any.
  String? get peerId => _peer?.monitorId;

  /// Starts listening. With the default [port] of 0 the OS picks a free one.
  Future<void> start({InternetAddress? address, int port = 0}) async {
    if (_http != null) throw StateError('Server already running');
    final http = await HttpServer.bind(
      address ?? InternetAddress.anyIPv4,
      port,
    );
    _http = http;
    http.listen(_handleRequest);
  }

  /// Sends [message] to the authenticated monitor.
  ///
  /// Only [OfferMessage], [AnswerMessage], [IceCandidateMessage] and
  /// [ByeMessage] can be sent; the handshake is handled here.
  void send(SignalingMessage message) {
    final peer = _peer;
    if (peer == null) throw StateError('No monitor connected');
    if (!_isSessionMessage(message)) {
      throw ArgumentError.value(message, 'message', 'not a session message');
    }
    peer.socket.add(message.encode());
  }

  /// Says goodbye to the current monitor, if any, and keeps the server up.
  Future<void> disconnectPeer() async {
    final peer = _peer;
    if (peer == null) return;
    _dropPeer(peer, SignalingDisconnectReason.closedLocally);
    peer.closing = true;
    peer.socket.add(const ByeMessage().encode());
    await peer.socket.close(WebSocketStatus.normalClosure);
  }

  /// Closes every connection and stops listening.
  Future<void> stop() async {
    final http = _http;
    if (http == null) return;
    _http = null;
    await disconnectPeer();
    for (final conn in _pending.toList()) {
      conn.dispose();
      await conn.socket.close(WebSocketStatus.goingAway);
    }
    _pending.clear();
    await http.close(force: true);
  }

  /// Stops the server and closes [events].
  Future<void> dispose() async {
    await stop();
    await _events.close();
  }

  Future<void> _handleRequest(HttpRequest request) async {
    if (!WebSocketTransformer.isUpgradeRequest(request)) {
      request.response.statusCode = HttpStatus.badRequest;
      await request.response.close();
      return;
    }
    if (_pending.length >= maxPendingConnections) {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
      return;
    }
    final WebSocket socket;
    try {
      socket = await WebSocketTransformer.upgrade(request);
    } on Object {
      return;
    }
    if (_http == null) {
      await socket.close(WebSocketStatus.goingAway);
      return;
    }
    socket.pingInterval = pingInterval;
    final conn = _Connection(socket);
    _pending.add(conn);
    conn.authTimer = Timer(authTimeout, () {
      _reject(conn, SignalingErrorCode.timeout, 'Authentication timed out');
    });
    socket.listen(
      (data) => _handleData(conn, data),
      onDone: () => _handleDone(conn),
      onError: (Object _) {},
      cancelOnError: false,
    );
    socket.add(
      ChallengeMessage(cameraId: cameraId, nonce: conn.nonce).encode(),
    );
  }

  void _handleData(_Connection conn, Object? data) {
    if (conn.closing) return;
    if (data is! String || data.length > maxMessageLength) {
      _reject(conn, SignalingErrorCode.protocolError, 'Invalid frame');
      return;
    }
    final SignalingMessage message;
    try {
      message = SignalingMessage.decode(data);
    } on FormatException catch (e) {
      _reject(conn, SignalingErrorCode.protocolError, e.message);
      return;
    }
    if (conn.name == null) {
      _authenticate(conn, message);
    } else if (identical(conn, _peer)) {
      _handleSessionMessage(conn, message);
    }
  }

  void _authenticate(_Connection conn, SignalingMessage message) {
    if (message is! HelloMessage) {
      _reject(conn, SignalingErrorCode.protocolError, 'Expected hello');
      return;
    }
    if (message.version != signalingProtocolVersion) {
      _reject(
        conn,
        SignalingErrorCode.unsupportedVersion,
        'Camera speaks version $signalingProtocolVersion',
      );
      return;
    }
    final monitorId = message.deviceId;
    if (monitorId.isEmpty ||
        monitorId.length > 64 ||
        message.nonce.length < 16 ||
        message.nonce.length > 64 ||
        (message.pin == null) == (message.proof == null)) {
      _reject(conn, SignalingErrorCode.protocolError, 'Invalid hello');
      return;
    }

    final List<int> secret;
    final bool newlyPaired;
    final proof = message.proof;
    if (proof != null) {
      final known = pairedMonitors.secretFor(monitorId);
      if (known == null) {
        _reject(conn, SignalingErrorCode.notPaired, 'Monitor not paired');
        return;
      }
      final expected = computeProof(
        secret: known,
        role: ProofRole.monitor,
        cameraId: cameraId,
        monitorId: monitorId,
        cameraNonce: conn.nonce,
        monitorNonce: message.nonce,
      );
      if (!constantTimeEquals(expected, proof)) {
        _reject(conn, SignalingErrorCode.invalidProof, 'Wrong proof');
        return;
      }
      secret = known;
      newlyPaired = false;
    } else {
      final remaining = guard.remainingLock;
      if (remaining != null) {
        _reject(
          conn,
          SignalingErrorCode.locked,
          'Too many wrong PINs',
          retryAfter: remaining,
        );
        return;
      }
      if (!pinsMatch(pin, message.pin!)) {
        guard.recordFailure();
        _reject(conn, SignalingErrorCode.invalidPin, 'Wrong PIN');
        return;
      }
      guard.recordSuccess();
      secret = pairedMonitors.pair(monitorId, message.name);
      newlyPaired = true;
    }

    conn.authTimer?.cancel();
    _pending.remove(conn);
    conn.name = message.name;
    conn.monitorId = monitorId;

    final previous = _peer;
    if (previous != null) {
      _dropPeer(previous, SignalingDisconnectReason.replaced);
      _reject(previous, SignalingErrorCode.replaced, 'Another monitor joined');
    }
    _peer = conn;
    conn.socket.add(
      WelcomeMessage(
        name: cameraName,
        proof: computeProof(
          secret: secret,
          role: ProofRole.camera,
          cameraId: cameraId,
          monitorId: monitorId,
          cameraNonce: conn.nonce,
          monitorNonce: message.nonce,
        ),
        secret: newlyPaired ? encodeBase64Url(secret) : null,
      ).encode(),
    );
    _events.add(
      PeerConnected(
        message.name,
        monitorId: monitorId,
        newlyPaired: newlyPaired,
      ),
    );
  }

  /// Drops the active monitor if it is [monitorId], e.g. after the parent
  /// forgot it on the camera.
  Future<void> disconnectMonitor(String monitorId) async {
    if (_peer?.monitorId == monitorId) await disconnectPeer();
  }

  void _handleSessionMessage(_Connection conn, SignalingMessage message) {
    if (message is ByeMessage) {
      _dropPeer(conn, SignalingDisconnectReason.bye);
      conn.closing = true;
      conn.socket.close(WebSocketStatus.normalClosure);
      return;
    }
    if (!_isSessionMessage(message)) {
      _dropPeer(conn, SignalingDisconnectReason.protocolError);
      _reject(conn, SignalingErrorCode.protocolError, 'Unexpected message');
      return;
    }
    _events.add(PeerMessage(message));
  }

  void _handleDone(_Connection conn) {
    conn.dispose();
    _pending.remove(conn);
    _dropPeer(conn, SignalingDisconnectReason.connectionLost);
  }

  /// Forgets [conn] as the active peer and reports it, once.
  void _dropPeer(_Connection conn, SignalingDisconnectReason reason) {
    if (!identical(conn, _peer)) return;
    _peer = null;
    _events.add(PeerDisconnected(reason));
  }

  void _reject(
    _Connection conn,
    SignalingErrorCode code,
    String message, {
    Duration? retryAfter,
  }) {
    if (conn.closing) return;
    conn.closing = true;
    conn.dispose();
    _pending.remove(conn);
    conn.socket.add(
      ErrorMessage(
        code: code,
        message: message,
        retryAfter: retryAfter,
      ).encode(),
    );
    conn.socket.close(WebSocketStatus.policyViolation, code.wireName);
  }

  static bool _isSessionMessage(SignalingMessage message) =>
      message is OfferMessage ||
      message is AnswerMessage ||
      message is IceCandidateMessage ||
      message is ByeMessage;
}

class _Connection {
  _Connection(this.socket);

  final WebSocket socket;
  Timer? authTimer;

  /// The camera's nonce for this connection.
  final String nonce = generateNonce();

  /// Set once the monitor is accepted.
  String? name;
  String? monitorId;
  bool closing = false;

  void dispose() => authTimer?.cancel();
}

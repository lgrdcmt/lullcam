import 'dart:async';
import 'dart:io';

import '../pairing/credentials.dart';
import 'pin.dart';
import 'signaling_exception.dart';
import 'signaling_message.dart';

/// How the monitor proves it may connect.
sealed class MonitorAuth {
  const MonitorAuth();
}

/// First pairing: the 6 digit PIN shown on the camera (typed or read from the
/// QR code). On success the camera hands out a secret for next time.
final class PinAuth extends MonitorAuth {
  const PinAuth(this.pin);

  final String pin;

  @override
  String toString() => 'PinAuth()';
}

/// Already paired: proves knowledge of the secret without sending it.
final class SecretAuth extends MonitorAuth {
  const SecretAuth(this.secret);

  final List<int> secret;

  @override
  String toString() => 'SecretAuth()';
}

/// WebSocket signaling client that runs on the monitor.
///
/// Create it with [SignalingClient.connect], which only returns once the
/// camera has accepted the monitor and proved who it is.
class SignalingClient {
  SignalingClient._(this._socket);

  final WebSocket _socket;

  /// Id the camera sent in its [ChallengeMessage].
  late final String cameraId;

  /// Name the camera sent in its [WelcomeMessage], e.g. "Quarto do bebê".
  late final String cameraName;

  /// The pairing secret: new after a [PinAuth], the same after a
  /// [SecretAuth]. Store it to reconnect without the PIN.
  late final List<int> secret;

  /// Whether this connection created a new pairing (with the PIN).
  late final bool newlyPaired;

  final _messages = StreamController<SignalingMessage>();
  final _done = Completer<SignalingDisconnectReason>();
  SignalingDisconnectReason? _reason;

  /// Connects to the camera at [host]:[port] and authenticates with [auth].
  ///
  /// [deviceId] and [name] identify this monitor. With [expectedCameraId],
  /// the connection fails with [SignalingErrorCode.wrongCamera] if another
  /// camera answers at that address.
  ///
  /// [timeout] covers both the TCP connection and the handshake.
  ///
  /// Throws a [SignalingException] whose code tells the UI what to show:
  /// [SignalingErrorCode.invalidPin], [SignalingErrorCode.locked] (with
  /// `retryAfter`), [SignalingErrorCode.notPaired],
  /// [SignalingErrorCode.unreachable], [SignalingErrorCode.timeout], and so
  /// on.
  static Future<SignalingClient> connect({
    required String host,
    required int port,
    required String deviceId,
    required String name,
    required MonitorAuth auth,
    String? expectedCameraId,
    Duration timeout = const Duration(seconds: 10),
    Duration? pingInterval = const Duration(seconds: 5),
  }) async {
    if (auth is PinAuth && !isValidPinFormat(auth.pin)) {
      throw const SignalingException(
        SignalingErrorCode.invalidPin,
        'PIN must have $pinLength digits',
      );
    }
    final uri = Uri(scheme: 'ws', host: host, port: port, path: '/');
    final httpClient = HttpClient()..connectionTimeout = timeout;
    final connecting = WebSocket.connect(
      uri.toString(),
      customClient: httpClient,
    );

    final WebSocket socket;
    try {
      socket = await connecting.timeout(timeout);
    } on TimeoutException {
      // Close the socket if the handshake finishes after we gave up.
      unawaited(connecting.then((s) => s.close(), onError: (Object _) {}));
      throw const SignalingException(
        SignalingErrorCode.timeout,
        'Camera did not answer',
      );
    } on Object catch (e) {
      throw SignalingException(SignalingErrorCode.unreachable, '$e');
    } finally {
      httpClient.close();
    }
    socket.pingInterval = pingInterval;

    final client = SignalingClient._(socket);
    final monitorNonce = generateNonce();
    ChallengeMessage? challenge;
    final welcome = Completer<void>();

    void fail(SignalingException e) {
      if (!welcome.isCompleted) welcome.completeError(e);
    }

    void onHandshake(SignalingMessage message) {
      switch (message) {
        case ChallengeMessage() when challenge == null:
          if (message.version != signalingProtocolVersion) {
            fail(
              const SignalingException(
                SignalingErrorCode.unsupportedVersion,
                'Camera speaks another version',
              ),
            );
            return;
          }
          if (expectedCameraId != null &&
              message.cameraId != expectedCameraId) {
            fail(
              const SignalingException(
                SignalingErrorCode.wrongCamera,
                'Another camera answered at this address',
              ),
            );
            return;
          }
          challenge = message;
          socket.add(
            HelloMessage(
              name: name,
              deviceId: deviceId,
              nonce: monitorNonce,
              pin: switch (auth) {
                PinAuth(:final pin) => pin,
                SecretAuth() => null,
              },
              proof: switch (auth) {
                PinAuth() => null,
                SecretAuth(:final secret) => computeProof(
                  secret: secret,
                  role: ProofRole.monitor,
                  cameraId: message.cameraId,
                  monitorId: deviceId,
                  cameraNonce: message.nonce,
                  monitorNonce: monitorNonce,
                ),
              },
            ).encode(),
          );
        case WelcomeMessage() when challenge != null:
          final List<int> secret;
          try {
            secret = switch (auth) {
              SecretAuth(:final secret) => secret,
              PinAuth() => decodeBase64Url(message.secret ?? ''),
            };
          } on FormatException {
            fail(
              const SignalingException(
                SignalingErrorCode.protocolError,
                'Invalid secret',
              ),
            );
            return;
          }
          final expected = computeProof(
            secret: secret,
            role: ProofRole.camera,
            cameraId: challenge!.cameraId,
            monitorId: deviceId,
            cameraNonce: challenge!.nonce,
            monitorNonce: monitorNonce,
          );
          if (secret.length < secretLength ||
              !constantTimeEquals(expected, message.proof)) {
            fail(
              const SignalingException(
                SignalingErrorCode.wrongCamera,
                'Camera could not prove the pairing',
              ),
            );
            return;
          }
          client
            ..cameraId = challenge!.cameraId
            ..cameraName = message.name
            ..secret = secret
            ..newlyPaired = auth is PinAuth;
          welcome.complete();
        case ErrorMessage(:final code, :final retryAfter):
          fail(SignalingException(code, message.message, retryAfter));
        default:
          fail(
            const SignalingException(
              SignalingErrorCode.protocolError,
              'Unexpected message during the handshake',
            ),
          );
      }
    }

    socket.listen(
      (data) {
        if (welcome.isCompleted) {
          // Buffered in [messages] even before connect() returns.
          client._handleData(data);
          return;
        }
        try {
          if (data is! String) throw const FormatException('Binary frame');
          onHandshake(SignalingMessage.decode(data));
        } on FormatException catch (e) {
          fail(SignalingException(SignalingErrorCode.protocolError, '$e'));
        }
      },
      onDone: () {
        fail(
          const SignalingException(
            SignalingErrorCode.unreachable,
            'Camera closed the connection',
          ),
        );
        client._handleDone();
      },
      onError: (Object _) {},
      cancelOnError: false,
    );

    try {
      await welcome.future.timeout(timeout);
    } on TimeoutException {
      await socket.close(WebSocketStatus.goingAway);
      throw const SignalingException(
        SignalingErrorCode.timeout,
        'Camera did not answer the handshake',
      );
    } on SignalingException {
      await socket.close(WebSocketStatus.normalClosure);
      rethrow;
    }
    return client;
  }

  /// Offers, answers and ICE candidates from the camera.
  ///
  /// Single subscription and buffered, so nothing sent right after the
  /// welcome is lost. Closes when the connection ends.
  Stream<SignalingMessage> get messages => _messages.stream;

  /// Completes when the connection ends, with the reason. Anything other
  /// than [SignalingDisconnectReason.bye] or
  /// [SignalingDisconnectReason.closedLocally] should be shown to the parent
  /// and trigger a reconnection.
  Future<SignalingDisconnectReason> get done => _done.future;

  bool get isConnected => !_done.isCompleted && _reason == null;

  /// Sends an offer, answer or ICE candidate to the camera.
  void send(SignalingMessage message) {
    if (!isConnected) throw StateError('Not connected');
    if (message is! OfferMessage &&
        message is! AnswerMessage &&
        message is! IceCandidateMessage) {
      throw ArgumentError.value(message, 'message', 'not a session message');
    }
    _socket.add(message.encode());
  }

  /// Says goodbye and closes the connection.
  Future<void> close() async {
    if (!isConnected) return;
    _reason = SignalingDisconnectReason.closedLocally;
    _socket.add(const ByeMessage().encode());
    await _socket.close(WebSocketStatus.normalClosure);
  }

  void _handleData(Object? data) {
    if (_reason != null) return;
    final SignalingMessage message;
    try {
      if (data is! String) throw const FormatException('Binary frame');
      message = SignalingMessage.decode(data);
    } on FormatException {
      _closeWith(SignalingDisconnectReason.protocolError);
      return;
    }
    switch (message) {
      case OfferMessage() || AnswerMessage() || IceCandidateMessage():
        _messages.add(message);
      case ByeMessage():
        _closeWith(SignalingDisconnectReason.bye);
      case ErrorMessage(code: SignalingErrorCode.replaced):
        _closeWith(SignalingDisconnectReason.replaced);
      case ErrorMessage() ||
          ChallengeMessage() ||
          HelloMessage() ||
          WelcomeMessage():
        _closeWith(SignalingDisconnectReason.protocolError);
    }
  }

  void _closeWith(SignalingDisconnectReason reason) {
    _reason = reason;
    _socket.close(WebSocketStatus.normalClosure);
  }

  void _handleDone() {
    if (_done.isCompleted) return;
    _messages.close();
    _done.complete(_reason ?? SignalingDisconnectReason.connectionLost);
  }
}

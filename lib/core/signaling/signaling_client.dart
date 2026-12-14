import 'dart:async';
import 'dart:io';

import 'pin.dart';
import 'signaling_exception.dart';
import 'signaling_message.dart';

/// WebSocket signaling client that runs on the monitor.
///
/// Create it with [SignalingClient.connect], which only returns once the
/// camera has accepted the PIN.
class SignalingClient {
  SignalingClient._(this._socket);

  final WebSocket _socket;

  /// Name the camera sent in its [WelcomeMessage], e.g. "Quarto do bebê".
  late final String cameraName;

  final _messages = StreamController<SignalingMessage>();
  final _done = Completer<SignalingDisconnectReason>();
  SignalingDisconnectReason? _reason;

  /// Connects to the camera at [host]:[port] and authenticates with [pin].
  ///
  /// [timeout] covers both the TCP connection and the PIN check.
  ///
  /// Throws a [SignalingException] whose code tells the UI what to show:
  /// [SignalingErrorCode.invalidPin], [SignalingErrorCode.locked] (with
  /// `retryAfter`), [SignalingErrorCode.unreachable],
  /// [SignalingErrorCode.timeout], and so on.
  static Future<SignalingClient> connect({
    required String host,
    required int port,
    required String pin,
    required String name,
    Duration timeout = const Duration(seconds: 10),
    Duration? pingInterval = const Duration(seconds: 5),
  }) async {
    if (!isValidPinFormat(pin)) {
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
    final welcome = Completer<WelcomeMessage>();
    socket.listen(
      (data) {
        if (welcome.isCompleted) {
          // Buffered in [messages] even before connect() returns.
          client._handleData(data);
          return;
        }
        try {
          final message = SignalingMessage.decode(data as String);
          switch (message) {
            case WelcomeMessage():
              client.cameraName = message.name;
              welcome.complete(message);
            case ErrorMessage(:final code, :final retryAfter):
              welcome.completeError(
                SignalingException(code, message.message, retryAfter),
              );
            default:
              welcome.completeError(
                const SignalingException(
                  SignalingErrorCode.protocolError,
                  'Expected welcome',
                ),
              );
          }
        } on Object catch (e) {
          welcome.completeError(
            SignalingException(SignalingErrorCode.protocolError, '$e'),
          );
        }
      },
      onDone: () {
        if (!welcome.isCompleted) {
          welcome.completeError(
            const SignalingException(
              SignalingErrorCode.unreachable,
              'Camera closed the connection',
            ),
          );
        }
        client._handleDone();
      },
      onError: (Object _) {},
      cancelOnError: false,
    );

    socket.add(HelloMessage(pin: pin, name: name).encode());

    try {
      await welcome.future.timeout(timeout);
    } on TimeoutException {
      await socket.close(WebSocketStatus.goingAway);
      throw const SignalingException(
        SignalingErrorCode.timeout,
        'Camera did not answer the PIN',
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
      case ErrorMessage() || HelloMessage() || WelcomeMessage():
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

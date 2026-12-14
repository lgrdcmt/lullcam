import 'signaling_message.dart';

/// Why a signaling connection ended.
enum SignalingDisconnectReason {
  /// The other side sent [ByeMessage] and closed on purpose.
  bye,

  /// Another monitor authenticated and took over (monitor side), or this
  /// monitor was replaced by a new connection (camera side).
  replaced,

  /// The other side broke the protocol.
  protocolError,

  /// This side called close/stop.
  closedLocally,

  /// The socket closed or stopped answering pings without a goodbye.
  /// This is the case the monitor must show as "Conexão perdida".
  connectionLost,
}

/// Thrown by `SignalingClient.connect` when the monitor cannot pair.
class SignalingException implements Exception {
  const SignalingException(this.code, [this.message, this.retryAfter]);

  /// What went wrong. Besides the codes the camera sends, the client uses
  /// [SignalingErrorCode.unreachable] and [SignalingErrorCode.timeout] for
  /// network failures.
  final SignalingErrorCode code;
  final String? message;

  /// For [SignalingErrorCode.locked]: when the user can try again.
  final Duration? retryAfter;

  @override
  String toString() =>
      'SignalingException(${code.wireName}'
      '${message == null ? '' : ': $message'})';
}

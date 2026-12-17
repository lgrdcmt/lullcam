import '../../core/signaling/signaling.dart';

/// When the monitor tries again after "Conexão perdida": 5 s, then 10 s,
/// then every 30 s until it works or the parent gives up.
class ReconnectBackoff {
  ReconnectBackoff([this.delays = defaultDelays])
    : assert(delays.isNotEmpty, 'needs at least one delay');

  static const List<Duration> defaultDelays = [
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 30),
  ];

  final List<Duration> delays;
  int _attempt = 0;

  /// How many attempts were scheduled since the last [reset].
  int get attempt => _attempt;

  /// The wait before the next attempt. The last delay repeats forever.
  Duration next() {
    final index = _attempt < delays.length ? _attempt : delays.length - 1;
    _attempt++;
    return delays[index];
  }

  /// Call after a successful connection.
  void reset() => _attempt = 0;
}

/// Whether trying again with the same pairing can work.
///
/// Network failures are worth retrying: the camera may be back on the Wi-Fi
/// in a moment, maybe at another address that mDNS will find. If the camera
/// forgot this monitor, or refuses the PIN, retrying would never work.
bool shouldRetryAfter(SignalingErrorCode code) => switch (code) {
  SignalingErrorCode.unreachable ||
  SignalingErrorCode.timeout ||
  SignalingErrorCode.wrongCamera ||
  SignalingErrorCode.protocolError ||
  SignalingErrorCode.replaced ||
  SignalingErrorCode.unknown => true,
  SignalingErrorCode.invalidPin ||
  SignalingErrorCode.notPaired ||
  SignalingErrorCode.invalidProof ||
  SignalingErrorCode.locked ||
  SignalingErrorCode.unsupportedVersion => false,
};

/// Whether the monitor should keep trying after an established connection
/// ended for [reason].
///
/// A paired monitor also comes back after the camera said goodbye, so closing
/// and reopening the camera needs no touch on the monitor. It gives up only
/// when the parent hung up or another monitor took over (retrying would make
/// the two monitors take turns kicking each other out).
bool shouldReconnectAfter(SignalingDisconnectReason reason) => switch (reason) {
  SignalingDisconnectReason.closedLocally ||
  SignalingDisconnectReason.replaced => false,
  SignalingDisconnectReason.bye ||
  SignalingDisconnectReason.protocolError ||
  SignalingDisconnectReason.connectionLost => true,
};

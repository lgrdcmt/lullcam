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

/// Whether trying again with the same address and PIN can work.
///
/// A wrong PIN usually means the camera screen was reopened and shows a new
/// PIN, so retrying would only lock the camera. Network failures are worth
/// retrying: the camera may be back on the Wi-Fi in a moment.
bool shouldRetryAfter(SignalingErrorCode code) => switch (code) {
  SignalingErrorCode.unreachable ||
  SignalingErrorCode.timeout ||
  SignalingErrorCode.protocolError ||
  SignalingErrorCode.replaced ||
  SignalingErrorCode.unknown => true,
  SignalingErrorCode.invalidPin ||
  SignalingErrorCode.locked ||
  SignalingErrorCode.unsupportedVersion => false,
};

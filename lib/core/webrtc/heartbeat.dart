import 'dart:async';

import 'channel_message.dart';

/// The monitor's side of the heartbeat: sends a ping every [interval] and
/// calls [onTimeout] once if no pong arrives for [timeout].
///
/// The camera answers each ping with a pong (see `CameraSession`). This is
/// what notices a camera that vanished without a word (battery died, Wi-Fi
/// dropped, app killed), which WebRTC alone can take 30 s or more to report.
class Heartbeat {
  Heartbeat({
    required this.send,
    required this.onTimeout,
    this.interval = defaultInterval,
    this.timeout = defaultTimeout,
  }) : assert(timeout > interval, 'timeout must cover more than one ping');

  static const Duration defaultInterval = Duration(seconds: 2);
  static const Duration defaultTimeout = Duration(seconds: 6);

  final void Function(PingMessage ping) send;
  final void Function() onTimeout;
  final Duration interval;
  final Duration timeout;

  Timer? _pings;
  Timer? _deadline;
  int _seq = 0;

  bool get isRunning => _pings != null;

  /// Starts pinging. The [timeout] counts from now, so a camera that never
  /// answers is also caught. Does nothing if already running.
  void start() {
    if (isRunning) return;
    _pings = Timer.periodic(interval, (_) => _ping());
    _armDeadline();
    _ping();
  }

  /// Call with every pong from the camera.
  void onPong(PongMessage pong) {
    if (!isRunning) return;
    // Any pong proves the camera is alive, even a late one.
    _armDeadline();
  }

  void stop() {
    _pings?.cancel();
    _pings = null;
    _deadline?.cancel();
    _deadline = null;
  }

  void _ping() => send(PingMessage(_seq++));

  void _armDeadline() {
    _deadline?.cancel();
    _deadline = Timer(timeout, () {
      stop();
      onTimeout();
    });
  }
}

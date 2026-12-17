import 'dart:async';

import 'audio_level.dart';
import 'sound_detector.dart';
import 'sound_event.dart';

/// Polls the microphone level on the camera and feeds a [SoundDetector].
///
/// [readStats] returns the current WebRTC stats for the microphone (or null
/// when there are none yet). Each event the detector returns goes to
/// [onEvent].
class SoundSampler {
  SoundSampler({
    required this.readStats,
    required this.detector,
    required this.onEvent,
    this.onLevel,
    this.interval = defaultInterval,
  });

  static const Duration defaultInterval = Duration(milliseconds: 250);

  final Future<AudioSourceStats?> Function() readStats;
  final SoundDetector detector;
  final void Function(SoundEvent event) onEvent;

  /// Every level read, for a live meter.
  final void Function(double level)? onLevel;
  final Duration interval;

  final _meter = AudioLevelMeter();
  final _clock = Stopwatch();
  Timer? _timer;
  bool _reading = false;

  bool get isRunning => _timer != null;

  void start() {
    if (isRunning) return;
    _meter.reset();
    detector.reset();
    _clock
      ..reset()
      ..start();
    _timer = Timer.periodic(interval, (_) => _sample());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _clock.stop();
  }

  Future<void> _sample() async {
    // getStats can be slow on a busy device: skip a tick instead of piling up.
    if (_reading) return;
    _reading = true;
    try {
      final stats = await readStats();
      if (!isRunning || stats == null) return;
      final level = _meter.update(stats);
      if (level == null) return;
      onLevel?.call(level);
      final event = detector.addSample(level, _clock.elapsed);
      if (event != null) onEvent(event);
    } on Object {
      // Stats are best effort: try again on the next tick.
    } finally {
      _reading = false;
    }
  }
}

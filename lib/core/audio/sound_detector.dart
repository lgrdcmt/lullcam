import 'sound_detection_config.dart';
import 'sound_event.dart';

/// Decides when the microphone level means "the baby is making noise".
///
/// Feed it level samples with [addSample]. It returns a [SoundEvent] when the
/// level has stayed at or above [SoundDetectionConfig.threshold] for at least
/// [SoundDetectionConfig.minDuration], and at most once per
/// [SoundDetectionConfig.cooldown] while the noise goes on.
///
/// It has no timers and no platform code: time comes in with each sample, so
/// the logic can be tested without a device. On the camera, pass the elapsed
/// time of a [Stopwatch] (monotonic) rather than the wall clock.
class SoundDetector {
  SoundDetector([SoundDetectionConfig? config])
    : _config = config ?? SoundDetectionConfig();

  SoundDetectionConfig _config;

  /// Start of the current loud stretch, or null when it is quiet.
  Duration? _loudSince;

  /// Highest level in the current loud stretch.
  double _peak = 0;

  /// When the last event was emitted, or null if none yet.
  Duration? _lastEventAt;

  /// Timestamp of the previous sample, to detect time going backwards.
  Duration? _lastSampleAt;

  SoundDetectionConfig get config => _config;

  /// Applies new settings, for example after the monitor moves the slider.
  ///
  /// Any loud stretch in progress starts over, so the new minimum duration is
  /// measured in full. The cooldown since the last event is kept.
  set config(SoundDetectionConfig value) {
    _config = value;
    _resetStretch();
  }

  /// Adds one level sample (0.0 to 1.0) taken at [timestamp].
  ///
  /// Returns an event when one should be sent to the monitor, otherwise null.
  SoundEvent? addSample(double level, Duration timestamp) {
    final previous = _lastSampleAt;
    _lastSampleAt = timestamp;
    if (previous != null && timestamp < previous) {
      // Clock went backwards (e.g. stopwatch restarted): start clean.
      reset();
      _lastSampleAt = timestamp;
    }

    if (level.isNaN || level < _config.threshold) {
      _resetStretch();
      return null;
    }

    final loudSince = _loudSince ??= timestamp;
    if (level > _peak) _peak = level;

    if (timestamp - loudSince < _config.minDuration) return null;

    final lastEventAt = _lastEventAt;
    if (lastEventAt != null && timestamp - lastEventAt < _config.cooldown) {
      return null;
    }

    final event = SoundEvent(level: _peak > 1 ? 1 : _peak);
    _lastEventAt = timestamp;
    // Report the peak of the next stretch, not this one again.
    _peak = level;
    return event;
  }

  /// Forgets all state, including the cooldown.
  void reset() {
    _resetStretch();
    _lastEventAt = null;
    _lastSampleAt = null;
  }

  void _resetStretch() {
    _loudSince = null;
    _peak = 0;
  }
}

import 'dart:math' as math;
import 'dart:typed_data';

/// Root mean square of 16-bit PCM samples, normalized to 0.0..1.0.
///
/// Use this when reading raw microphone samples. When using WebRTC's
/// `audioLevel` stat instead, the value is already on the same scale.
/// Returns 0.0 for an empty buffer.
double pcm16Rms(Int16List samples) {
  if (samples.isEmpty) return 0;
  var sumOfSquares = 0.0;
  for (final sample in samples) {
    sumOfSquares += sample * sample;
  }
  final rms = math.sqrt(sumOfSquares / samples.length) / 32768;
  return rms > 1 ? 1 : rms;
}

/// One reading of WebRTC's audio source stats (`media-source`, kind `audio`)
/// for the camera's microphone.
typedef AudioSourceStats = ({
  /// Recent level, 0.0 to 1.0.
  double? audioLevel,

  /// Running sum of level² × seconds since the track started.
  double? totalAudioEnergy,

  /// Running seconds of audio measured since the track started.
  double? totalSamplesDuration,
});

/// Turns successive [AudioSourceStats] into one level per reading.
///
/// `audioLevel` alone is a snapshot of the last few milliseconds, so short
/// clicks can look loud and a cry can dip between syllables. When the energy
/// counters are there, this returns the average level since the previous
/// reading instead, `sqrt(Δenergy / Δduration)`, on the same 0.0 to 1.0 scale
/// (as the WebRTC stats spec suggests).
class AudioLevelMeter {
  double? _lastEnergy;
  double? _lastDuration;

  /// Returns the level for [stats], or null when there is nothing to report.
  double? update(AudioSourceStats stats) {
    final energy = stats.totalAudioEnergy;
    final duration = stats.totalSamplesDuration;
    final lastEnergy = _lastEnergy;
    final lastDuration = _lastDuration;
    _lastEnergy = energy;
    _lastDuration = duration;

    if (energy != null &&
        duration != null &&
        lastEnergy != null &&
        lastDuration != null) {
      final dEnergy = energy - lastEnergy;
      final dDuration = duration - lastDuration;
      // Counters reset (new track) or did not move: fall back to the snapshot.
      if (dDuration > 0 && dEnergy >= 0) {
        return _clamp(math.sqrt(dEnergy / dDuration));
      }
    }
    final level = stats.audioLevel;
    return level == null ? null : _clamp(level);
  }

  void reset() {
    _lastEnergy = null;
    _lastDuration = null;
  }

  static double _clamp(double value) =>
      value.isNaN ? 0 : (value < 0 ? 0 : (value > 1 ? 1 : value));
}

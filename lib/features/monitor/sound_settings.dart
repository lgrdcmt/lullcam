import 'dart:convert';
import 'dart:math' as math;

import '../../core/audio/sound_detection_config.dart';
import '../../core/pairing/key_value_store.dart';

/// Loads and saves the parent's sound alert settings on the monitor.
class SoundSettingsStore {
  SoundSettingsStore(this._store);

  static const _key = 'lullcam.soundConfig';

  final KeyValueStore _store;

  /// The saved settings, or the defaults if none or unreadable.
  Future<SoundDetectionConfig> load() async {
    try {
      final text = await _store.read(_key);
      if (text == null) return SoundDetectionConfig();
      final json = jsonDecode(text);
      if (json is Map<String, Object?>) {
        return SoundDetectionConfig.fromJson(json);
      }
    } on Object {
      // Fall back to the defaults.
    }
    return SoundDetectionConfig();
  }

  Future<void> save(SoundDetectionConfig config) =>
      _store.write(_key, jsonEncode(config.toJson()));
}

/// Maps the "Sensibilidade" slider (1 to 10) to the detection threshold.
///
/// Loudness is perceived on a log scale, so each step multiplies the
/// threshold by the same factor: 1 needs a loud cry ([maxThreshold]),
/// 10 reacts to a whimper ([minThreshold]).
abstract final class Sensitivity {
  static const int min = 1;
  static const int max = 10;
  static const double maxThreshold = 0.5;
  static const double minThreshold = 0.02;

  static double toThreshold(int sensitivity) {
    final s = sensitivity.clamp(min, max);
    final t = (s - min) / (max - min);
    return maxThreshold * math.pow(minThreshold / maxThreshold, t);
  }

  /// The closest slider step to [threshold].
  static int fromThreshold(double threshold) {
    final clamped = threshold.clamp(minThreshold, maxThreshold);
    final t =
        math.log(clamped / maxThreshold) /
        math.log(minThreshold / maxThreshold);
    return (min + t * (max - min)).round().clamp(min, max);
  }
}

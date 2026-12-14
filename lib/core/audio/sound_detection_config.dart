/// Settings for sound detection, chosen on the monitor and sent to the camera.
///
/// The level scale is linear from 0.0 (silence) to 1.0 (full scale), the same
/// scale as WebRTC's `audioLevel` stat and as [pcm16Rms].
class SoundDetectionConfig {
  /// Creates a config. Throws [ArgumentError] if a value is out of range.
  SoundDetectionConfig({
    this.threshold = defaultThreshold,
    this.minDuration = defaultMinDuration,
    this.cooldown = defaultCooldown,
  }) {
    if (threshold.isNaN || threshold <= 0 || threshold > 1) {
      throw ArgumentError.value(threshold, 'threshold', 'must be in (0, 1]');
    }
    if (minDuration.isNegative) {
      throw ArgumentError.value(minDuration, 'minDuration', 'must be >= 0');
    }
    if (cooldown.isNegative) {
      throw ArgumentError.value(cooldown, 'cooldown', 'must be >= 0');
    }
  }

  /// Parses a `{"type":"sound_config", ...}` data channel message.
  ///
  /// Missing fields fall back to the defaults. Throws [FormatException] if the
  /// message has the wrong type or a field is invalid.
  factory SoundDetectionConfig.fromJson(Map<String, Object?> json) {
    if (json['type'] != messageType) {
      throw FormatException('Expected type "$messageType"', json['type']);
    }
    try {
      return SoundDetectionConfig(
        threshold: _readDouble(json, 'threshold') ?? defaultThreshold,
        minDuration: _readMs(json, 'minDurationMs') ?? defaultMinDuration,
        cooldown: _readMs(json, 'cooldownMs') ?? defaultCooldown,
      );
    } on ArgumentError catch (e) {
      throw FormatException('Invalid sound config: ${e.message}', json);
    }
  }

  /// Value of the `type` field in the data channel message.
  static const String messageType = 'sound_config';

  static const double defaultThreshold = 0.15;
  static const Duration defaultMinDuration = Duration(milliseconds: 1000);
  static const Duration defaultCooldown = Duration(seconds: 5);

  /// Level at or above which a sample counts as "loud".
  final double threshold;

  /// How long the level must stay loud before an event is sent.
  final Duration minDuration;

  /// Minimum time between two events, so a long cry does not flood the
  /// data channel.
  final Duration cooldown;

  Map<String, Object?> toJson() => {
    'type': messageType,
    'threshold': threshold,
    'minDurationMs': minDuration.inMilliseconds,
    'cooldownMs': cooldown.inMilliseconds,
  };

  SoundDetectionConfig copyWith({
    double? threshold,
    Duration? minDuration,
    Duration? cooldown,
  }) => SoundDetectionConfig(
    threshold: threshold ?? this.threshold,
    minDuration: minDuration ?? this.minDuration,
    cooldown: cooldown ?? this.cooldown,
  );

  @override
  bool operator ==(Object other) =>
      other is SoundDetectionConfig &&
      other.threshold == threshold &&
      other.minDuration == minDuration &&
      other.cooldown == cooldown;

  @override
  int get hashCode => Object.hash(threshold, minDuration, cooldown);

  @override
  String toString() =>
      'SoundDetectionConfig(threshold: $threshold, '
      'minDuration: $minDuration, cooldown: $cooldown)';

  static double? _readDouble(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is num) return value.toDouble();
    throw FormatException('"$key" must be a number', value);
  }

  static Duration? _readMs(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is num && value.isFinite) {
      return Duration(milliseconds: value.round());
    }
    throw FormatException('"$key" must be a number of milliseconds', value);
  }
}

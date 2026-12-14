/// A "the baby is making noise" event, sent from the camera to the monitor
/// over the data channel as `{"type":"sound","level":x}`.
class SoundEvent {
  const SoundEvent({required this.level});

  /// Parses a `{"type":"sound","level":x}` message.
  ///
  /// Throws [FormatException] if the message is not a valid sound event.
  factory SoundEvent.fromJson(Map<String, Object?> json) {
    if (json['type'] != messageType) {
      throw FormatException('Expected type "$messageType"', json['type']);
    }
    final level = json['level'];
    if (level is! num || level.isNaN || level < 0 || level > 1) {
      throw FormatException('"level" must be a number in [0, 1]', level);
    }
    return SoundEvent(level: level.toDouble());
  }

  /// Value of the `type` field in the data channel message.
  static const String messageType = 'sound';

  /// Peak level (0.0 to 1.0) seen while the sound lasted.
  final double level;

  Map<String, Object?> toJson() => {'type': messageType, 'level': level};

  @override
  bool operator ==(Object other) => other is SoundEvent && other.level == level;

  @override
  int get hashCode => level.hashCode;

  @override
  String toString() => 'SoundEvent(level: $level)';
}

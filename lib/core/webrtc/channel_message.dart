import 'dart:convert';

import '../audio/sound_detection_config.dart';
import '../audio/sound_event.dart';

/// A message on the WebRTC data channel between camera and monitor.
///
/// Every message is a UTF-8 JSON object with a `type` field:
///
/// - `{"type":"ping","seq":n}` monitor to camera, every 2 s
/// - `{"type":"pong","seq":n}` camera to monitor, right away
/// - `{"type":"sound","level":x}` camera to monitor, the baby made noise
/// - `{"type":"sound_config","threshold":x,"minDurationMs":n,...}` monitor to
///   camera, when the channel opens and whenever the parent changes it
sealed class ChannelMessage {
  const ChannelMessage();

  /// Parses one data channel message. Returns null for anything unknown or
  /// invalid, so a newer peer can add message types without breaking us.
  static ChannelMessage? decode(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (json is! Map<String, Object?>) return null;
    try {
      return switch (json['type']) {
        PingMessage.messageType => PingMessage(_readSeq(json)),
        PongMessage.messageType => PongMessage(_readSeq(json)),
        SoundEvent.messageType => SoundMessage(SoundEvent.fromJson(json)),
        SoundDetectionConfig.messageType => SoundConfigMessage(
          SoundDetectionConfig.fromJson(json),
        ),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  Map<String, Object?> toJson();

  String encode() => jsonEncode(toJson());

  static int _readSeq(Map<String, Object?> json) {
    final seq = json['seq'];
    if (seq is int) return seq;
    throw FormatException('"seq" must be an integer', seq);
  }
}

/// Heartbeat sent by the monitor.
final class PingMessage extends ChannelMessage {
  const PingMessage(this.seq);

  static const String messageType = 'ping';

  final int seq;

  @override
  Map<String, Object?> toJson() => {'type': messageType, 'seq': seq};

  @override
  bool operator ==(Object other) => other is PingMessage && other.seq == seq;

  @override
  int get hashCode => Object.hash(messageType, seq);
}

/// The camera's answer to a [PingMessage], with the same [seq].
final class PongMessage extends ChannelMessage {
  const PongMessage(this.seq);

  static const String messageType = 'pong';

  final int seq;

  @override
  Map<String, Object?> toJson() => {'type': messageType, 'seq': seq};

  @override
  bool operator ==(Object other) => other is PongMessage && other.seq == seq;

  @override
  int get hashCode => Object.hash(messageType, seq);
}

/// The baby made noise.
final class SoundMessage extends ChannelMessage {
  const SoundMessage(this.event);

  final SoundEvent event;

  @override
  Map<String, Object?> toJson() => event.toJson();

  @override
  bool operator ==(Object other) =>
      other is SoundMessage && other.event == event;

  @override
  int get hashCode => event.hashCode;
}

/// New sound detection settings, chosen on the monitor.
final class SoundConfigMessage extends ChannelMessage {
  const SoundConfigMessage(this.config);

  final SoundDetectionConfig config;

  @override
  Map<String, Object?> toJson() => config.toJson();

  @override
  bool operator ==(Object other) =>
      other is SoundConfigMessage && other.config == config;

  @override
  int get hashCode => config.hashCode;
}

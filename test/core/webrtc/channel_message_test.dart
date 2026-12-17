import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/audio/sound_detection_config.dart';
import 'package:lullcam/core/audio/sound_event.dart';
import 'package:lullcam/core/webrtc/channel_message.dart';

void main() {
  test('encodes the documented wire format', () {
    expect(const PingMessage(3).encode(), '{"type":"ping","seq":3}');
    expect(const PongMessage(3).encode(), '{"type":"pong","seq":3}');
    expect(
      const SoundMessage(SoundEvent(level: 0.5)).encode(),
      '{"type":"sound","level":0.5}',
    );
  });

  test('round-trips every message', () {
    final messages = <ChannelMessage>[
      const PingMessage(0),
      const PongMessage(41),
      const SoundMessage(SoundEvent(level: 0.25)),
      const LevelMessage(0.125),
      SoundConfigMessage(
        SoundDetectionConfig(
          threshold: 0.3,
          minDuration: const Duration(milliseconds: 1500),
        ),
      ),
    ];
    for (final message in messages) {
      expect(ChannelMessage.decode(message.encode()), message);
    }
  });

  test('ignores unknown or broken messages', () {
    for (final text in [
      'not json',
      '[1,2]',
      '{"type":"video_off"}',
      '{"type":"ping"}',
      '{"type":"ping","seq":"1"}',
      '{"type":"sound","level":7}',
      '{"type":"level","level":-1}',
      '{"type":"sound_config","threshold":0}',
    ]) {
      expect(ChannelMessage.decode(text), isNull, reason: text);
    }
  });
}

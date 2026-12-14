import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/audio/audio_level.dart';
import 'package:lullcam/core/audio/sound_detection_config.dart';
import 'package:lullcam/core/audio/sound_event.dart';

Map<String, Object?> roundTrip(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  group('SoundEvent', () {
    test('serializes to the data channel format', () {
      expect(
        jsonEncode(const SoundEvent(level: 0.42).toJson()),
        '{"type":"sound","level":0.42}',
      );
    });

    test('round-trips through JSON', () {
      const event = SoundEvent(level: 0.7);
      expect(SoundEvent.fromJson(roundTrip(event.toJson())), event);
    });

    test('accepts an integer level', () {
      expect(SoundEvent.fromJson({'type': 'sound', 'level': 1}).level, 1.0);
    });

    test('rejects invalid messages', () {
      for (final json in <Map<String, Object?>>[
        {'type': 'ping', 'level': 0.5},
        {'type': 'sound'},
        {'type': 'sound', 'level': '0.5'},
        {'type': 'sound', 'level': -0.1},
        {'type': 'sound', 'level': 1.1},
      ]) {
        expect(() => SoundEvent.fromJson(json), throwsFormatException);
      }
    });
  });

  group('SoundDetectionConfig', () {
    test('round-trips through JSON', () {
      final config = SoundDetectionConfig(
        threshold: 0.3,
        minDuration: const Duration(milliseconds: 1500),
        cooldown: const Duration(seconds: 10),
      );
      expect(config.toJson(), {
        'type': 'sound_config',
        'threshold': 0.3,
        'minDurationMs': 1500,
        'cooldownMs': 10000,
      });
      expect(SoundDetectionConfig.fromJson(roundTrip(config.toJson())), config);
    });

    test('missing fields fall back to the defaults', () {
      final config = SoundDetectionConfig.fromJson({
        'type': 'sound_config',
        'threshold': 0.5,
      });
      expect(config.threshold, 0.5);
      expect(config.minDuration, SoundDetectionConfig.defaultMinDuration);
      expect(config.cooldown, SoundDetectionConfig.defaultCooldown);
    });

    test('rejects out-of-range values in the constructor', () {
      expect(() => SoundDetectionConfig(threshold: 0), throwsArgumentError);
      expect(() => SoundDetectionConfig(threshold: 1.01), throwsArgumentError);
      expect(
        () => SoundDetectionConfig(threshold: double.nan),
        throwsArgumentError,
      );
      expect(
        () => SoundDetectionConfig(minDuration: const Duration(seconds: -1)),
        throwsArgumentError,
      );
      expect(
        () => SoundDetectionConfig(cooldown: const Duration(seconds: -1)),
        throwsArgumentError,
      );
    });

    test('rejects invalid messages with FormatException', () {
      for (final json in <Map<String, Object?>>[
        {'type': 'sound', 'threshold': 0.5},
        {'type': 'sound_config', 'threshold': 2},
        {'type': 'sound_config', 'threshold': 'high'},
        {'type': 'sound_config', 'minDurationMs': -5},
        {'type': 'sound_config', 'cooldownMs': double.infinity},
      ]) {
        expect(
          () => SoundDetectionConfig.fromJson(json),
          throwsFormatException,
        );
      }
    });
  });

  group('pcm16Rms', () {
    test('is 0 for silence and for an empty buffer', () {
      expect(pcm16Rms(Int16List(0)), 0);
      expect(pcm16Rms(Int16List(480)), 0);
    });

    test('is about 1 for a full-scale square wave', () {
      final samples = Int16List.fromList(
        List.generate(480, (i) => i.isEven ? 32767 : -32768),
      );
      expect(pcm16Rms(samples), closeTo(1.0, 0.001));
    });

    test('is about 0.5 for a half-scale square wave', () {
      final samples = Int16List.fromList(
        List.generate(480, (i) => i.isEven ? 16384 : -16384),
      );
      expect(pcm16Rms(samples), closeTo(0.5, 0.001));
    });

    test('never exceeds 1', () {
      expect(pcm16Rms(Int16List.fromList([-32768, -32768])), 1.0);
    });
  });
}

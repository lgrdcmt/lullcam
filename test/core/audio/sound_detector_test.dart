import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/audio/sound_detection_config.dart';
import 'package:lullcam/core/audio/sound_detector.dart';
import 'package:lullcam/core/audio/sound_event.dart';

Duration ms(int value) => Duration(milliseconds: value);

/// Feeds a constant [level] every [step] ms from [from] to [to] (inclusive)
/// and returns the timestamps (in ms) where an event fired.
List<int> feed(
  SoundDetector detector,
  double level, {
  required int from,
  required int to,
  int step = 100,
}) {
  final fired = <int>[];
  for (var t = from; t <= to; t += step) {
    if (detector.addSample(level, ms(t)) != null) fired.add(t);
  }
  return fired;
}

void main() {
  final config = SoundDetectionConfig(
    threshold: 0.2,
    minDuration: ms(1000),
    cooldown: ms(5000),
  );

  group('SoundDetector', () {
    test('stays silent when the level is below the threshold', () {
      final detector = SoundDetector(config);
      expect(feed(detector, 0.19, from: 0, to: 10000), isEmpty);
    });

    test('fires once the level stays loud for minDuration', () {
      final detector = SoundDetector(config);
      expect(feed(detector, 0.5, from: 0, to: 900), isEmpty);
      expect(detector.addSample(0.5, ms(1000)), const SoundEvent(level: 0.5));
    });

    test('a level exactly at the threshold counts as loud', () {
      final detector = SoundDetector(config);
      expect(feed(detector, 0.2, from: 0, to: 1000), [1000]);
    });

    test('a short noise does not fire', () {
      final detector = SoundDetector(config);
      expect(feed(detector, 0.9, from: 0, to: 500), isEmpty);
      expect(detector.addSample(0.05, ms(600)), isNull);
      // A new loud stretch measures minDuration from scratch.
      expect(feed(detector, 0.9, from: 700, to: 1600), isEmpty);
      expect(detector.addSample(0.9, ms(1700)), isNotNull);
    });

    test('reports the peak level of the loud stretch', () {
      final detector = SoundDetector(config);
      detector.addSample(0.3, ms(0));
      detector.addSample(0.8, ms(400));
      detector.addSample(0.4, ms(800));
      expect(detector.addSample(0.3, ms(1000))?.level, 0.8);
    });

    test('repeats at most once per cooldown during a long noise', () {
      final detector = SoundDetector(config);
      expect(feed(detector, 0.5, from: 0, to: 12000), [1000, 6000, 11000]);
    });

    test('cooldown also applies to a new noise right after an event', () {
      final detector = SoundDetector(config);
      expect(feed(detector, 0.5, from: 0, to: 1000), [1000]);
      detector.addSample(0, ms(1100));
      // Loud again from 1200: minDuration is met at 2200, cooldown at 6000.
      expect(feed(detector, 0.5, from: 1200, to: 7000), [6000]);
    });

    test('minDuration of zero fires on the first loud sample', () {
      final detector = SoundDetector(
        config.copyWith(minDuration: Duration.zero),
      );
      expect(detector.addSample(0.5, ms(0)), isNotNull);
    });

    test('ignores NaN levels as quiet', () {
      final detector = SoundDetector(config);
      feed(detector, 0.5, from: 0, to: 900);
      expect(detector.addSample(double.nan, ms(950)), isNull);
      expect(detector.addSample(0.5, ms(1000)), isNull);
    });

    test('clamps the reported level to 1.0', () {
      final detector = SoundDetector(
        config.copyWith(minDuration: Duration.zero),
      );
      expect(detector.addSample(1.7, ms(0))?.level, 1.0);
    });

    test('changing the config restarts the loud stretch', () {
      final detector = SoundDetector(config);
      feed(detector, 0.5, from: 0, to: 900);
      detector.config = config.copyWith(threshold: 0.4);
      expect(detector.addSample(0.5, ms(1000)), isNull);
      expect(feed(detector, 0.5, from: 1100, to: 2000), [2000]);
    });

    test('a higher threshold set from the monitor ignores quieter sounds', () {
      final detector = SoundDetector(config);
      detector.config = config.copyWith(threshold: 0.6);
      expect(feed(detector, 0.5, from: 0, to: 5000), isEmpty);
    });

    test('recovers when time goes backwards', () {
      final detector = SoundDetector(config);
      feed(detector, 0.5, from: 5000, to: 5900);
      // Stopwatch restarted: no event from the old stretch, and no stale
      // cooldown blocking the next one.
      expect(feed(detector, 0.5, from: 0, to: 900), isEmpty);
      expect(detector.addSample(0.5, ms(1000)), isNotNull);
    });

    test('reset clears the cooldown', () {
      final detector = SoundDetector(config);
      expect(feed(detector, 0.5, from: 0, to: 1000), [1000]);
      detector.reset();
      expect(feed(detector, 0.5, from: 1100, to: 2100), [2100]);
    });

    test('uses the default config when none is given', () {
      expect(SoundDetector().config, SoundDetectionConfig());
    });
  });
}

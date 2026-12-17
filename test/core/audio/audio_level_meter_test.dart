import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/audio/audio_level.dart';

AudioSourceStats stats({double? level, double? energy, double? duration}) => (
  audioLevel: level,
  totalAudioEnergy: energy,
  totalSamplesDuration: duration,
);

void main() {
  test('uses the snapshot level when there are no counters', () {
    final meter = AudioLevelMeter();
    expect(meter.update(stats(level: 0.4)), 0.4);
    expect(meter.update(stats()), isNull);
  });

  test('averages over the interval with the energy counters', () {
    final meter = AudioLevelMeter();
    // First reading has nothing to compare with: snapshot.
    expect(meter.update(stats(level: 0.9, energy: 1, duration: 10)), 0.9);
    // 0.5 s at level 0.2: energy grows by 0.2² × 0.5 = 0.02.
    final level = meter.update(stats(level: 0.9, energy: 1.02, duration: 10.5));
    expect(level, closeTo(0.2, 1e-9));
  });

  test('falls back to the snapshot when the counters reset', () {
    final meter = AudioLevelMeter();
    meter.update(stats(level: 0.1, energy: 5, duration: 100));
    expect(meter.update(stats(level: 0.3, energy: 0.1, duration: 1)), 0.3);
  });

  test('clamps to 0..1', () {
    final meter = AudioLevelMeter();
    expect(meter.update(stats(level: 1.5)), 1);
    expect(meter.update(stats(level: -1)), 0);
    expect(meter.update(stats(level: math.sqrt(-1))), 0);
  });
}

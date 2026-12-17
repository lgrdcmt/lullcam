import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/audio/sound_detection_config.dart';
import 'package:lullcam/core/pairing/key_value_store.dart';
import 'package:lullcam/features/monitor/sound_settings.dart';
import 'package:lullcam/features/monitor/sound_settings_sheet.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('Sensitivity', () {
    test('ends of the slider are the ends of the threshold range', () {
      expect(
        Sensitivity.toThreshold(1),
        closeTo(Sensitivity.maxThreshold, 1e-9),
      );
      expect(
        Sensitivity.toThreshold(10),
        closeTo(Sensitivity.minThreshold, 1e-9),
      );
    });

    test('more sensitive means a lower threshold', () {
      for (var s = 1; s < 10; s++) {
        expect(
          Sensitivity.toThreshold(s + 1),
          lessThan(Sensitivity.toThreshold(s)),
        );
      }
    });

    test('round-trips every step', () {
      for (var s = 1; s <= 10; s++) {
        expect(Sensitivity.fromThreshold(Sensitivity.toThreshold(s)), s);
      }
    });

    test('the default threshold sits in the middle of the slider', () {
      final s = Sensitivity.fromThreshold(
        SoundDetectionConfig.defaultThreshold,
      );
      expect(s, inInclusiveRange(4, 6));
    });
  });

  group('SoundSettingsStore', () {
    test('defaults when nothing was saved or it is broken', () async {
      final store = MemoryKeyValueStore();
      expect(await SoundSettingsStore(store).load(), SoundDetectionConfig());
      store.values['lullcam.soundConfig'] = '{broken';
      expect(await SoundSettingsStore(store).load(), SoundDetectionConfig());
    });

    test('saves and loads', () async {
      final settings = SoundSettingsStore(MemoryKeyValueStore());
      final config = SoundDetectionConfig(
        threshold: 0.08,
        minDuration: const Duration(milliseconds: 2500),
      );
      await settings.save(config);
      expect(await settings.load(), config);
    });
  });

  testWidgets('sheet reports the new settings when a slider is released', (
    tester,
  ) async {
    final changes = <SoundDetectionConfig>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSoundSettingsSheet(
                context,
                initial: SoundDetectionConfig(),
                onChanged: changes.add,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Alerta de barulho'), findsOneWidget);
    expect(find.text('Avisar depois de 1 s de barulho'), findsOneWidget);

    // All the way right: most sensitive.
    await tester.drag(
      find.byKey(const Key('sound-sensitivity')),
      const Offset(1000, 0),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sensibilidade: 10'), findsOneWidget);
    expect(changes, hasLength(1));
    expect(changes.single.threshold, closeTo(Sensitivity.minThreshold, 1e-9));
    expect(changes.single.minDuration, const Duration(seconds: 1));
  });
}

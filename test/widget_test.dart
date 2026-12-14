import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lullcam/app/app.dart';

void main() {
  testWidgets('home shows camera and monitor options', (tester) async {
    await tester.pumpWidget(const LullCamApp());

    expect(find.text('Câmera'), findsOneWidget);
    expect(find.text('Monitor'), findsOneWidget);
  });

  testWidgets('app uses the dark theme by default', (tester) async {
    await tester.pumpWidget(const LullCamApp());

    final context = tester.element(find.text('LullCam'));
    expect(Theme.of(context).brightness, Brightness.dark);
  });

  testWidgets('tapping Câmera opens the camera screen', (tester) async {
    await tester.pumpWidget(const LullCamApp());

    await tester.tap(find.byKey(const Key('mode-camera')));
    await tester.pumpAndSettle();

    expect(find.text('Em construção'), findsOneWidget);
    expect(find.text('Câmera'), findsOneWidget);
  });

  testWidgets('tapping Monitor opens the monitor screen', (tester) async {
    await tester.pumpWidget(const LullCamApp());

    await tester.tap(find.byKey(const Key('mode-monitor')));
    await tester.pumpAndSettle();

    expect(find.text('Em construção'), findsOneWidget);
  });
}

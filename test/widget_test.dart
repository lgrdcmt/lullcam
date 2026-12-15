import 'package:flutter/services.dart';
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

  testWidgets('camera screen explains when the camera cannot open', (
    tester,
  ) async {
    // Simulate the parent denying camera access.
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('FlutterWebRTC.Method'),
      (call) async => throw PlatformException(code: 'NotAllowedError'),
    );
    messenger.setMockStreamHandler(
      const EventChannel('FlutterWebRTC.Event'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(
        const MethodChannel('FlutterWebRTC.Method'),
        null,
      );
      messenger.setMockStreamHandler(
        const EventChannel('FlutterWebRTC.Event'),
        null,
      );
    });
    await tester.pumpWidget(const LullCamApp());

    await tester.tap(find.byKey(const Key('mode-camera')));
    // The spinner never settles while the platform call is pending, so let
    // real time pass for the call to fail.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Câmera'), findsOneWidget);
    expect(
      find.textContaining('Não foi possível abrir a câmera'),
      findsOneWidget,
    );
  });

  testWidgets('monitor asks for the address and the PIN', (tester) async {
    await tester.pumpWidget(const LullCamApp());

    await tester.tap(find.byKey(const Key('mode-monitor')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('monitor-address')), findsOneWidget);
    expect(find.byKey(const Key('monitor-pin')), findsOneWidget);
  });

  testWidgets('monitor validates what was typed', (tester) async {
    await tester.pumpWidget(const LullCamApp());
    await tester.tap(find.byKey(const Key('mode-monitor')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('monitor-address')), '192.1');
    await tester.enterText(find.byKey(const Key('monitor-pin')), '12');
    await tester.tap(find.byKey(const Key('monitor-connect')));
    await tester.pump();

    expect(find.text('Use o formato 192.168.0.10:54321'), findsOneWidget);
    expect(find.text('O PIN tem 6 dígitos'), findsOneWidget);
  });
}

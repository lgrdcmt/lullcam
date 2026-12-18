import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lullcam/app/app.dart';
import 'package:lullcam/core/pairing/credentials.dart';
import 'package:lullcam/core/pairing/monitor_pairings.dart';
import 'package:lullcam/core/signaling/signaling.dart';
import 'package:lullcam/features/pairing/camera_discovery.dart';

import 'support/fake_services.dart';

void main() {
  late FakeServices fakes;
  Widget app() => LullCamApp(services: fakes.services);

  setUp(() => fakes = FakeServices());

  /// Like pumpAndSettle, for screens with a spinner that never settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Stands in for the flutter_webrtc platform side.
  void mockWebRtc(
    WidgetTester tester,
    Future<Object?> Function(MethodCall call) handler,
  ) {
    final messenger = tester.binding.defaultBinaryMessenger;
    const method = MethodChannel('FlutterWebRTC.Method');
    const events = [
      EventChannel('FlutterWebRTC.Event'),
      EventChannel('FlutterWebRTC/Texture1'),
    ];
    messenger.setMockMethodCallHandler(method, handler);
    for (final channel in events) {
      messenger.setMockStreamHandler(
        channel,
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
    }
    addTearDown(() {
      messenger.setMockMethodCallHandler(method, null);
      for (final channel in events) {
        messenger.setMockStreamHandler(channel, null);
      }
    });
  }

  Future<void> openMonitor(WidgetTester tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('mode-monitor')));
    // Loading the pairings is real async work.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await settle(tester);
  }

  testWidgets('home shows camera and monitor options', (tester) async {
    await tester.pumpWidget(app());

    expect(find.text('Câmera'), findsOneWidget);
    expect(find.text('Monitor'), findsOneWidget);
  });

  testWidgets('app uses the dark theme by default', (tester) async {
    await tester.pumpWidget(app());

    final context = tester.element(find.text('LullCam'));
    expect(Theme.of(context).brightness, Brightness.dark);
  });

  testWidgets('camera screen explains when the camera cannot open', (
    tester,
  ) async {
    // Simulate the parent denying camera access.
    mockWebRtc(
      tester,
      (call) async => throw PlatformException(code: 'NotAllowedError'),
    );
    await tester.pumpWidget(app());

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

  testWidgets('monitor offers QR code, typed address and the list', (
    tester,
  ) async {
    await openMonitor(tester);

    expect(fakes.discovery.started, isTrue);
    expect(find.text('Parear com a câmera'), findsOneWidget);
    expect(find.text('Procurando câmeras na rede…'), findsOneWidget);
    expect(find.byKey(const Key('monitor-scan-qr')), findsOneWidget);
    expect(find.byKey(const Key('monitor-type-address')), findsOneWidget);
  });

  testWidgets('cameras found on the network are listed', (tester) async {
    await openMonitor(tester);

    fakes.discovery.emit(const [
      DiscoveredCamera(
        id: 'cam-1',
        name: 'Quarto do bebê',
        host: '192.168.0.10',
        port: 5000,
      ),
    ]);
    await settle(tester);

    expect(find.byKey(const Key('found-cam-1')), findsOneWidget);
    expect(find.text('Quarto do bebê'), findsOneWidget);

    await tester.tap(find.byKey(const Key('found-cam-1')));
    await settle(tester);
    expect(find.byKey(const Key('pair-pin')), findsOneWidget);
  });

  testWidgets('paired cameras are listed and can be forgotten', (tester) async {
    final pairings = await MonitorPairings.load(fakes.store);
    await pairings.save(
      PairedCamera(
        id: 'cam-1',
        name: 'Quarto do bebê',
        secret: generateSecret(),
        host: '192.168.0.10',
        port: 5000,
        pairedAt: DateTime(2026),
      ),
    );
    await openMonitor(tester);

    expect(find.text('Minhas câmeras'), findsOneWidget);
    expect(find.byKey(const Key('paired-cam-1')), findsOneWidget);
    expect(find.textContaining('Não encontrada na rede'), findsOneWidget);
    expect(find.text('Parear outra câmera'), findsOneWidget);

    // Found on the network: shown as online, not as a new camera.
    fakes.discovery.emit(const [
      DiscoveredCamera(
        id: 'cam-1',
        name: 'Quarto do bebê',
        host: '192.168.0.20',
        port: 6000,
      ),
    ]);
    await settle(tester);
    expect(find.textContaining('Na rede'), findsOneWidget);
    expect(find.byKey(const Key('found-cam-1')), findsNothing);

    await tester.tap(find.byKey(const Key('forget-camera-cam-1')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('confirm-forget')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await settle(tester);

    expect(find.byKey(const Key('paired-cam-1')), findsNothing);
    final saved = await tester.runAsync(
      () => MonitorPairings.load(fakes.store),
    );
    expect(saved!.cameras, isEmpty);
  });

  testWidgets('a camera that forgot this monitor asks for the PIN at once', (
    tester,
  ) async {
    mockWebRtc(
      tester,
      (call) async =>
          call.method == 'createVideoRenderer' ? {'textureId': 1} : null,
    );
    // flutter_test fakes every HTTP client; this test needs a real socket.
    final httpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = httpOverrides);
    // A real camera that knows no monitor, so the saved secret is refused.
    final server = SignalingServer(
      pin: '123456',
      cameraName: 'Quarto do bebê',
      cameraId: 'cam-1',
    );
    await tester.runAsync(
      () => server.start(address: InternetAddress.loopbackIPv4),
    );
    addTearDown(() => tester.runAsync(server.dispose));

    final pairings = await MonitorPairings.load(fakes.store);
    await pairings.save(
      PairedCamera(
        id: 'cam-1',
        name: 'Quarto do bebê',
        secret: generateSecret(),
        host: '127.0.0.1',
        port: server.port,
        pairedAt: DateTime(2026),
      ),
    );
    await openMonitor(tester);

    await tester.tap(find.byKey(const Key('paired-cam-1')));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      if (find.byKey(const Key('pair-pin')).evaluate().isNotEmpty) break;
    }

    expect(find.byKey(const Key('pair-pin')), findsOneWidget);
    expect(find.textContaining('esqueceu este monitor'), findsOneWidget);
    expect(find.byKey(const Key('paired-cam-1')), findsNothing);
    // Listening in the background stops while waiting for the PIN.
    expect(fakes.background.calls, ['start', 'stop']);

    // Let the screen release the renderer while the mock is still in place.
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  });

  testWidgets('typed address and PIN are validated', (tester) async {
    await openMonitor(tester);
    await tester.tap(find.byKey(const Key('monitor-type-address')));
    await settle(tester);

    await tester.enterText(find.byKey(const Key('monitor-address')), '192.1');
    await tester.enterText(find.byKey(const Key('monitor-pin')), '12');
    await tester.tap(find.byKey(const Key('monitor-connect')));
    await tester.pump();

    expect(find.text('Use o formato 192.168.0.10:54321'), findsOneWidget);
    expect(find.text('O PIN tem 6 dígitos'), findsOneWidget);
  });
}

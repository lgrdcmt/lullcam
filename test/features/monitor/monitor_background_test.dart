import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/features/monitor/monitor_background.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('io.github.lgrdcmt.lullcam/monitor_background');
  late List<String> calls;

  setUp(() {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('starts once while reconnecting and stops once', () async {
    final background = PlatformMonitorBackground();
    await background.start();
    await background.start();
    await background.stop();
    await background.stop();
    expect(calls, ['start', 'stop']);
  });

  test('stop without start does nothing', () async {
    await PlatformMonitorBackground().stop();
    expect(calls, isEmpty);
  });

  test('a missing platform side does not break the monitor', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    final background = PlatformMonitorBackground();
    await background.start();
    await background.stop();
  });
}

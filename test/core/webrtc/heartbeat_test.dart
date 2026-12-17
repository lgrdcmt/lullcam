import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/webrtc/channel_message.dart';
import 'package:lullcam/core/webrtc/heartbeat.dart';

Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  late List<PingMessage> pings;
  late int timeouts;
  late Heartbeat heartbeat;

  setUp(() {
    pings = [];
    timeouts = 0;
    heartbeat = Heartbeat(
      send: pings.add,
      onTimeout: () => timeouts++,
      interval: const Duration(milliseconds: 20),
      timeout: const Duration(milliseconds: 100),
    );
  });

  tearDown(() => heartbeat.stop());

  test('pings right away and then on every interval', () async {
    heartbeat.start();
    expect(pings, [const PingMessage(0)]);
    await wait(70);
    expect(pings.length, greaterThanOrEqualTo(3));
    expect(pings.map((p) => p.seq), List.generate(pings.length, (i) => i));
  });

  test('times out once when the camera never answers', () async {
    heartbeat.start();
    await wait(160);
    expect(timeouts, 1);
    expect(heartbeat.isRunning, isFalse);
    final sent = pings.length;
    await wait(60);
    expect(pings.length, sent, reason: 'no pings after the timeout');
  });

  test('pongs keep it alive', () async {
    heartbeat.start();
    for (var i = 0; i < 8; i++) {
      await wait(30);
      heartbeat.onPong(PongMessage(pings.last.seq));
    }
    expect(timeouts, 0);
    expect(heartbeat.isRunning, isTrue);
  });

  test('stop cancels the timeout', () async {
    heartbeat
      ..start()
      ..stop();
    await wait(150);
    expect(timeouts, 0);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/pairing/camera_pairings.dart';
import 'package:lullcam/core/pairing/credentials.dart';
import 'package:lullcam/core/pairing/key_value_store.dart';
import 'package:lullcam/core/pairing/monitor_pairings.dart';

void main() {
  group('CameraPairings', () {
    test('keeps its id, port and monitors across openings', () async {
      final store = MemoryKeyValueStore();
      final first = await CameraPairings.load(store);
      final secret = first.pair('mon-1', 'iPhone');
      first.lastPort = 54321;
      await first.saved;

      final again = await CameraPairings.load(store);
      expect(again.cameraId, first.cameraId);
      expect(again.lastPort, 54321);
      expect(again.secretFor('mon-1'), secret);
      expect(again.monitors.single.name, 'iPhone');
      expect(again.secretFor('unknown'), isNull);
    });

    test('pairing again replaces the secret', () async {
      final pairings = await CameraPairings.load(MemoryKeyValueStore());
      final old = pairings.pair('mon-1', 'iPhone');
      final renewed = pairings.pair('mon-1', 'iPhone');
      expect(renewed, isNot(old));
      expect(pairings.monitors, hasLength(1));
    });

    test('forget removes the monitor for good', () async {
      final store = MemoryKeyValueStore();
      final pairings = await CameraPairings.load(store);
      pairings.pair('mon-1', 'iPhone');
      pairings.pair('mon-2', 'iPad');
      await pairings.forget('mon-1');

      final again = await CameraPairings.load(store);
      expect(again.secretFor('mon-1'), isNull);
      expect(again.monitors.map((m) => m.id), ['mon-2']);
    });

    test('a corrupt document starts fresh instead of crashing', () async {
      final store = MemoryKeyValueStore({CameraPairings.storageKey: '{oops'});
      final pairings = await CameraPairings.load(store);
      expect(pairings.cameraId, isNotEmpty);
      expect(pairings.monitors, isEmpty);
    });
  });

  test('a failed read throws instead of overwriting the pairings', () async {
    final store = _FailingStore();
    await expectLater(CameraPairings.load(store), throwsStateError);
    await expectLater(MonitorPairings.load(store), throwsStateError);
    expect(store.writes, 0);
  });

  group('MonitorPairings', () {
    PairedCamera camera(String id, {DateTime? lastConnectedAt}) => PairedCamera(
      id: id,
      name: 'Câmera $id',
      secret: generateSecret(),
      host: '192.168.0.10',
      port: 5000,
      pairedAt: DateTime(2026),
      lastConnectedAt: lastConnectedAt,
    );

    test('keeps its id and cameras across openings', () async {
      final store = MemoryKeyValueStore();
      final first = await MonitorPairings.load(store);
      final cam = camera('a', lastConnectedAt: DateTime(2026, 12, 17));
      await first.save(cam);

      final again = await MonitorPairings.load(store);
      expect(again.deviceId, first.deviceId);
      final loaded = again.byId('a')!;
      expect(loaded.name, 'Câmera a');
      expect(loaded.secret, cam.secret);
      expect(loaded.host, '192.168.0.10');
      expect(loaded.port, 5000);
      expect(loaded.lastConnectedAt, DateTime(2026, 12, 17));
    });

    test('lists the most recently used first', () async {
      final pairings = await MonitorPairings.load(MemoryKeyValueStore());
      await pairings.save(camera('old', lastConnectedAt: DateTime(2026, 1)));
      await pairings.save(camera('new', lastConnectedAt: DateTime(2026, 6)));
      await pairings.save(camera('never'));
      expect(pairings.cameras.map((c) => c.id), ['new', 'old', 'never']);
    });

    test('a new address replaces the old one', () async {
      final pairings = await MonitorPairings.load(MemoryKeyValueStore());
      final cam = camera('a');
      await pairings.save(cam);
      await pairings.save(cam.copyWith(host: '192.168.0.99', port: 6000));
      expect(pairings.cameras.single.host, '192.168.0.99');
      expect(pairings.cameras.single.port, 6000);
    });

    test('forget', () async {
      final store = MemoryKeyValueStore();
      final pairings = await MonitorPairings.load(store);
      await pairings.save(camera('a'));
      await pairings.forget('a');
      expect((await MonitorPairings.load(store)).cameras, isEmpty);
    });
  });
}

class _FailingStore implements KeyValueStore {
  int writes = 0;

  @override
  Future<String?> read(String key) async => throw StateError('locked');

  @override
  Future<void> write(String key, String value) async => writes++;

  @override
  Future<void> delete(String key) async {}
}

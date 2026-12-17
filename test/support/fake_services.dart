import 'dart:async';

import 'package:lullcam/app/services.dart';
import 'package:lullcam/core/pairing/key_value_store.dart';
import 'package:lullcam/features/pairing/camera_discovery.dart';

class FakeDiscovery implements CameraDiscovery {
  final _controller = StreamController<List<DiscoveredCamera>>.broadcast();
  List<DiscoveredCamera> _current = const [];
  bool started = false;

  void emit(List<DiscoveredCamera> cameras) {
    _current = cameras;
    _controller.add(cameras);
  }

  @override
  Stream<List<DiscoveredCamera>> get cameras => _controller.stream;

  @override
  List<DiscoveredCamera> get current => _current;

  @override
  Future<void> start() async => started = true;

  @override
  Future<void> stop() async => started = false;
}

class FakeAdvertiser implements CameraAdvertiser {
  Map<String, Object?>? announced;

  @override
  Future<void> start({
    required String name,
    required int port,
    required String cameraId,
    String? address,
  }) async {
    announced = {
      'name': name,
      'port': port,
      'cameraId': cameraId,
      'address': address,
    };
  }

  @override
  Future<void> stop() async => announced = null;
}

/// Services backed by memory, with handles for the test.
class FakeServices {
  final store = MemoryKeyValueStore();
  final discovery = FakeDiscovery();
  final advertiser = FakeAdvertiser();

  AppServices get services => AppServices(
    store: store,
    createDiscovery: () => discovery,
    createAdvertiser: () => advertiser,
  );
}

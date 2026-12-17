import '../core/pairing/key_value_store.dart';
import '../features/pairing/camera_discovery.dart';

/// Platform services the screens use, swappable in tests.
class AppServices {
  const AppServices({
    required this.store,
    required this.createDiscovery,
    required this.createAdvertiser,
  });

  /// The real services: Keychain/Keystore and Bonjour/NSD.
  factory AppServices.platform() => const AppServices(
    store: SecureKeyValueStore(),
    createDiscovery: BonsoirCameraDiscovery.new,
    createAdvertiser: BonsoirCameraAdvertiser.new,
  );

  /// Where pairings are saved.
  final KeyValueStore store;
  final CameraDiscovery Function() createDiscovery;
  final CameraAdvertiser Function() createAdvertiser;
}

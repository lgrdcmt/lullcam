import '../core/pairing/key_value_store.dart';
import '../features/monitor/alert_player.dart';
import '../features/monitor/monitor_background.dart';
import '../features/pairing/camera_discovery.dart';

/// Platform services the screens use, swappable in tests.
class AppServices {
  const AppServices({
    required this.store,
    required this.createDiscovery,
    required this.createAdvertiser,
    required this.createAlertPlayer,
    required this.createMonitorBackground,
  });

  /// The real services: Keychain/Keystore and Bonjour/NSD.
  factory AppServices.platform() => const AppServices(
    store: SecureKeyValueStore(),
    createDiscovery: BonsoirCameraDiscovery.new,
    createAdvertiser: BonsoirCameraAdvertiser.new,
    createAlertPlayer: JustAudioAlertPlayer.new,
    createMonitorBackground: PlatformMonitorBackground.new,
  );

  /// Where pairings are saved.
  final KeyValueStore store;
  final CameraDiscovery Function() createDiscovery;
  final CameraAdvertiser Function() createAdvertiser;

  /// Sound and vibration for the monitor's alerts.
  final AlertPlayer Function() createAlertPlayer;

  /// Keeps the monitor listening with the screen locked.
  final MonitorBackground Function() createMonitorBackground;
}

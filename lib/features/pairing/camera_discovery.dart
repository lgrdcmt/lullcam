import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';

import '../../core/signaling/signaling_message.dart';

/// mDNS/Bonjour service type announced by cameras. Must match
/// `NSBonjourServices` in `ios/Runner/Info.plist`.
const String lullcamServiceType = '_lullcam._tcp';

/// TXT record keys (short, as RFC 6763 recommends).
abstract final class LullcamTxt {
  /// The camera's stable id, to recognize a paired camera at a new address.
  static const id = 'id';

  /// Signaling protocol version.
  static const version = 'v';

  /// The IPv4 address the camera thinks it has, used when the platform does
  /// not report resolved addresses.
  static const ip = 'ip';
}

/// A camera found on the local network.
class DiscoveredCamera {
  const DiscoveredCamera({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    this.version,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final int? version;

  @override
  bool operator ==(Object other) =>
      other is DiscoveredCamera &&
      other.id == id &&
      other.name == name &&
      other.host == host &&
      other.port == port &&
      other.version == version;

  @override
  int get hashCode => Object.hash(id, name, host, port, version);

  @override
  String toString() => 'DiscoveredCamera($name, $id, $host:$port)';
}

/// TXT attributes a camera announces.
Map<String, String> cameraTxtRecord({
  required String cameraId,
  String? address,
}) => {
  LullcamTxt.id: cameraId,
  LullcamTxt.version: '$signalingProtocolVersion',
  LullcamTxt.ip: ?address,
};

/// Builds a [DiscoveredCamera] from a resolved mDNS service, or null if it is
/// not usable (no id, no address).
///
/// Prefers a resolved IPv4 address, then the address from the TXT record,
/// then the `.local` hostname (which Android cannot always resolve).
DiscoveredCamera? discoveredCameraFrom({
  required String name,
  required int port,
  required Map<String, String> attributes,
  List<String> hostAddresses = const [],
  String? hostname,
}) {
  final id = attributes[LullcamTxt.id];
  if (id == null || id.isEmpty || port <= 0) return null;
  final ipv4 = hostAddresses.where(_isIpv4).firstOrNull;
  final txtIp = attributes[LullcamTxt.ip];
  final host =
      ipv4 ??
      (txtIp != null && _isIpv4(txtIp) ? txtIp : null) ??
      (hostname == null || hostname.isEmpty ? null : _trimDot(hostname));
  if (host == null) return null;
  return DiscoveredCamera(
    id: id,
    name: name,
    host: host,
    port: port,
    version: int.tryParse(attributes[LullcamTxt.version] ?? ''),
  );
}

bool _isIpv4(String address) =>
    InternetAddress.tryParse(address)?.type == InternetAddressType.IPv4;

String _trimDot(String host) =>
    host.endsWith('.') ? host.substring(0, host.length - 1) : host;

/// Finds cameras on the local network.
abstract interface class CameraDiscovery {
  /// Cameras found so far. Emits the whole list on every change.
  Stream<List<DiscoveredCamera>> get cameras;

  List<DiscoveredCamera> get current;

  /// Starts searching. Fails silently if mDNS is not available: the QR code
  /// and the typed address still work.
  Future<void> start();

  Future<void> stop();
}

/// [CameraDiscovery] over Bonjour (iOS) and NSD (Android) via `bonsoir`.
class BonsoirCameraDiscovery implements CameraDiscovery {
  final _cameras = StreamController<List<DiscoveredCamera>>.broadcast();

  /// Keyed by service name, which is unique on the network.
  final _found = <String, DiscoveredCamera>{};
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _events;

  @override
  Stream<List<DiscoveredCamera>> get cameras => _cameras.stream;

  @override
  List<DiscoveredCamera> get current => List.unmodifiable(_found.values);

  @override
  Future<void> start() async {
    if (_discovery != null) return;
    try {
      final discovery = BonsoirDiscovery(type: lullcamServiceType);
      _discovery = discovery;
      await discovery.initialize();
      _events = discovery.eventStream?.listen(
        (event) => _onEvent(discovery, event),
        onError: (Object _) {},
      );
      await discovery.start();
    } on Object {
      // No mDNS here (or blocked): keep the list empty.
    }
  }

  void _onEvent(BonsoirDiscovery discovery, BonsoirDiscoveryEvent event) {
    switch (event) {
      case BonsoirDiscoveryServiceFoundEvent(:final service):
        try {
          discovery.serviceResolver.resolveService(service);
        } on Object {
          // Ignore: another event may resolve it.
        }
      case BonsoirDiscoveryServiceResolvedEvent(:final service) ||
          BonsoirDiscoveryServiceUpdatedEvent(:final service):
        final camera = discoveredCameraFrom(
          name: service.name,
          port: service.port,
          attributes: service.attributes,
          hostAddresses: service.hostAddresses,
          hostname: service.hostname,
        );
        if (camera == null) return;
        if (_found[service.name] == camera) return;
        _found[service.name] = camera;
        _emit();
      case BonsoirDiscoveryServiceLostEvent(:final service):
        if (_found.remove(service.name) != null) _emit();
      default:
        break;
    }
  }

  void _emit() {
    if (!_cameras.isClosed) _cameras.add(current);
  }

  @override
  Future<void> stop() async {
    final discovery = _discovery;
    _discovery = null;
    await _events?.cancel();
    _events = null;
    _found.clear();
    try {
      await discovery?.stop();
    } on Object {
      // Already gone.
    }
  }
}

/// Announces this camera on the local network.
abstract interface class CameraAdvertiser {
  /// Starts announcing. Fails silently if mDNS is not available.
  Future<void> start({
    required String name,
    required int port,
    required String cameraId,
    String? address,
  });

  Future<void> stop();
}

/// [CameraAdvertiser] over Bonjour (iOS) and NSD (Android) via `bonsoir`.
class BonsoirCameraAdvertiser implements CameraAdvertiser {
  BonsoirBroadcast? _broadcast;

  @override
  Future<void> start({
    required String name,
    required int port,
    required String cameraId,
    String? address,
  }) async {
    await stop();
    try {
      final broadcast = BonsoirBroadcast(
        service: BonsoirService(
          name: name,
          type: lullcamServiceType,
          port: port,
          attributes: cameraTxtRecord(cameraId: cameraId, address: address),
        ),
      );
      _broadcast = broadcast;
      await broadcast.initialize();
      await broadcast.start();
    } on Object {
      // No mDNS: the QR code and the typed address still work.
    }
  }

  @override
  Future<void> stop() async {
    final broadcast = _broadcast;
    _broadcast = null;
    try {
      await broadcast?.stop();
    } on Object {
      // Already gone.
    }
  }
}

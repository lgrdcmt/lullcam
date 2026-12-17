import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/signaling/signaling_message.dart';
import 'package:lullcam/features/pairing/camera_discovery.dart';

void main() {
  test('TXT record carries the id, the version and the address', () {
    expect(cameraTxtRecord(cameraId: 'cam', address: '192.168.0.10'), {
      'id': 'cam',
      'v': '$signalingProtocolVersion',
      'ip': '192.168.0.10',
    });
    expect(cameraTxtRecord(cameraId: 'cam'), isNot(contains('ip')));
  });

  group('discoveredCameraFrom', () {
    DiscoveredCamera? from({
      Map<String, String> attributes = const {'id': 'cam', 'v': '2'},
      List<String> hostAddresses = const [],
      String? hostname,
      int port = 5000,
    }) => discoveredCameraFrom(
      name: 'Quarto do bebê',
      port: port,
      attributes: attributes,
      hostAddresses: hostAddresses,
      hostname: hostname,
    );

    test('prefers a resolved IPv4 address', () {
      final camera = from(
        attributes: const {'id': 'cam', 'v': '2', 'ip': '10.0.0.9'},
        hostAddresses: const ['fe80::1', '192.168.0.10'],
        hostname: 'iPad.local.',
      )!;
      expect(camera.host, '192.168.0.10');
      expect(camera.port, 5000);
      expect(camera.id, 'cam');
      expect(camera.name, 'Quarto do bebê');
      expect(camera.version, 2);
    });

    test('falls back to the TXT address, then the hostname', () {
      expect(
        from(
          attributes: const {'id': 'cam', 'ip': '10.0.0.9'},
          hostAddresses: const ['fe80::1'],
          hostname: 'iPad.local.',
        )!.host,
        '10.0.0.9',
      );
      expect(from(hostname: 'iPad.local.')!.host, 'iPad.local');
    });

    test('ignores services without an id or an address', () {
      expect(from(attributes: const {}, hostname: 'x.local'), isNull);
      expect(from(), isNull);
      expect(from(hostname: 'x.local', port: 0), isNull);
      expect(from(attributes: const {'id': 'cam', 'ip': 'garbage'}), isNull);
    });
  });
}

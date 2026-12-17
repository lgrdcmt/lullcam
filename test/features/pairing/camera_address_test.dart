import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/features/pairing/camera_address.dart';

void main() {
  test('parses an address with port', () {
    expect(parseCameraAddress('192.168.0.10:54321'), (
      host: '192.168.0.10',
      port: 54321,
    ));
  });

  test('ignores spaces and accepts commas', () {
    expect(parseCameraAddress(' 192,168,0,10 : 8080 '), (
      host: '192.168.0.10',
      port: 8080,
    ));
  });

  test('rejects bad input', () {
    for (final input in [
      '',
      '192.168.0.10',
      '192.168.0:80',
      '256.1.1.1:80',
      '192.168.0.10:0',
      '192.168.0.10:70000',
      'camera.local:80',
    ]) {
      expect(parseCameraAddress(input), isNull, reason: input);
    }
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/pairing/pairing_link.dart';

void main() {
  test('round trip', () {
    const link = PairingLink(
      host: '192.168.0.10',
      port: 54321,
      pin: '042137',
      cameraId: 'abc_-123',
    );
    final text = link.toString();
    expect(text, 'lullcam://192.168.0.10:54321?pin=042137&id=abc_-123');
    final parsed = PairingLink.tryParse(text)!;
    expect(parsed.host, '192.168.0.10');
    expect(parsed.port, 54321);
    expect(parsed.pin, '042137');
    expect(parsed.cameraId, 'abc_-123');
  });

  test('the camera id is optional', () {
    final parsed = PairingLink.tryParse('lullcam://10.0.0.2:8080?pin=123456')!;
    expect(parsed.cameraId, isNull);
  });

  test('rejects anything else', () {
    for (final text in [
      '',
      'hello',
      'https://192.168.0.10:54321?pin=042137',
      'lullcam://192.168.0.10?pin=042137',
      'lullcam://192.168.0.10:54321',
      'lullcam://192.168.0.10:54321?pin=12',
      'lullcam://192.168.0.10:54321?pin=abcdef',
      'lullcam://:54321?pin=042137',
    ]) {
      expect(PairingLink.tryParse(text), isNull, reason: text);
    }
  });
}

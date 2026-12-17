import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/network/local_address.dart';

void main() {
  test('prefers the Wi-Fi interface on iOS', () {
    expect(
      pickLocalAddress({
        'lo0': ['127.0.0.1'],
        'pdp_ip0': ['10.20.30.40'],
        'utun0': ['10.8.0.2'],
        'en0': ['192.168.0.15'],
      }),
      '192.168.0.15',
    );
  });

  test('prefers wlan0 on Android', () {
    expect(
      pickLocalAddress({
        'rmnet_data0': ['100.64.1.2'],
        'wlan0': ['192.168.1.7'],
      }),
      '192.168.1.7',
    );
  });

  test('falls back to another usable interface', () {
    expect(
      pickLocalAddress({
        'lo': ['127.0.0.1'],
        'eth0': ['169.254.3.4', '10.0.0.5'],
      }),
      '10.0.0.5',
    );
  });

  test('returns null without a usable address', () {
    expect(
      pickLocalAddress({
        'lo': ['127.0.0.1'],
        'pdp_ip0': ['10.1.1.1'],
      }),
      isNull,
    );
  });
}

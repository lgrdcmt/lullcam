import 'dart:io';

/// Picks the address the monitor should use to reach this device.
///
/// [interfaces] maps interface names to their IPv4 addresses. Wi-Fi
/// interfaces (`en0` on iOS, `wlan0` on Android) come first; loopback,
/// link-local (169.254.x.x) and cellular (`pdp_ip`, `rmnet`) addresses are
/// skipped. Returns null if nothing usable is found.
String? pickLocalAddress(Map<String, List<String>> interfaces) {
  String? fallback;
  for (final MapEntry(key: name, value: addresses) in interfaces.entries) {
    if (_isCellular(name)) continue;
    for (final address in addresses) {
      if (!_isUsable(address)) continue;
      if (_isWifi(name)) return address;
      fallback ??= address;
    }
  }
  return fallback;
}

/// Reads the device's interfaces and applies [pickLocalAddress].
Future<String?> findLocalAddress() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  return pickLocalAddress({
    for (final i in interfaces)
      i.name: [for (final a in i.addresses) a.address],
  });
}

bool _isWifi(String name) => name == 'en0' || name.startsWith('wlan');

bool _isCellular(String name) =>
    name.startsWith('pdp_ip') || name.startsWith('rmnet');

bool _isUsable(String address) =>
    !address.startsWith('127.') && !address.startsWith('169.254.');

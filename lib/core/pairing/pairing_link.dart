import '../signaling/pin.dart';

/// What the camera's QR code carries: where to connect and the PIN.
///
/// Format: `lullcam://192.168.0.10:54321?pin=042137&id=<cameraId>`.
class PairingLink {
  const PairingLink({
    required this.host,
    required this.port,
    required this.pin,
    this.cameraId,
  });

  static const scheme = 'lullcam';

  final String host;
  final int port;
  final String pin;
  final String? cameraId;

  @override
  String toString() => Uri(
    scheme: scheme,
    host: host,
    port: port,
    queryParameters: {'pin': pin, 'id': ?cameraId},
  ).toString();

  /// Parses a scanned QR code. Returns null if it is not a LullCam link.
  static PairingLink? tryParse(String text) {
    final Uri uri;
    try {
      uri = Uri.parse(text.trim());
    } on FormatException {
      return null;
    }
    if (uri.scheme != scheme || uri.host.isEmpty || !uri.hasPort) return null;
    final pin = uri.queryParameters['pin'];
    if (pin == null || !isValidPinFormat(pin)) return null;
    if (uri.port < 1 || uri.port > 65535) return null;
    final id = uri.queryParameters['id'];
    return PairingLink(
      host: uri.host,
      port: uri.port,
      pin: pin,
      cameraId: id == null || id.isEmpty ? null : id,
    );
  }
}

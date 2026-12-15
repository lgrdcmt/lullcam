/// Host and port of a camera's signaling server, as shown on the camera
/// screen (`192.168.0.10:54321`).
typedef CameraAddress = ({String host, int port});

/// Parses what the parent typed, e.g. `192.168.0.10:54321`.
///
/// Spaces are ignored and a comma is accepted in place of the dots, since
/// some numeric keyboards only have a comma. Returns null if it is not an
/// IPv4 address followed by a port.
CameraAddress? parseCameraAddress(String input) {
  final text = input.replaceAll(' ', '').replaceAll(',', '.');
  final match = RegExp(r'^(\d{1,3}(?:\.\d{1,3}){3}):(\d{1,5})$')
      .firstMatch(text);
  if (match == null) return null;
  final host = match.group(1)!;
  if (host.split('.').any((part) => int.parse(part) > 255)) return null;
  final port = int.parse(match.group(2)!);
  if (port < 1 || port > 65535) return null;
  return (host: host, port: port);
}

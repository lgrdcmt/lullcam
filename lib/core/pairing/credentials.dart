import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Bytes in a pairing secret (256 bits).
const int secretLength = 32;

/// Bytes in a device id or a nonce (128 bits).
const int idLength = 16;

/// Random bytes from a cryptographically secure source.
Uint8List randomBytes(int length, [Random? random]) {
  final source = random ?? Random.secure();
  return Uint8List.fromList([
    for (var i = 0; i < length; i++) source.nextInt(256),
  ]);
}

/// Base64url without padding, safe in JSON, URLs and mDNS TXT records.
String encodeBase64Url(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

/// Decodes [encodeBase64Url]. Throws a [FormatException] if invalid.
Uint8List decodeBase64Url(String text) =>
    base64Url.decode(base64Url.normalize(text));

/// A new random id for a camera or a monitor, e.g. `q3J0nU8yYb1kTq7cX2Zr9A`.
String generateDeviceId([Random? random]) =>
    encodeBase64Url(randomBytes(idLength, random));

/// A new random nonce for one authentication.
String generateNonce([Random? random]) =>
    encodeBase64Url(randomBytes(idLength, random));

/// A new pairing secret, shared by one camera and one monitor.
Uint8List generateSecret([Random? random]) => randomBytes(secretLength, random);

/// Which side computes the proof. Each side proves with a different label,
/// so a proof sent by one side can never be replayed as the other.
enum ProofRole { monitor, camera }

/// HMAC-SHA256 proof that the sender knows [secret], bound to both devices
/// and to both nonces of this connection, so it cannot be replayed.
String computeProof({
  required List<int> secret,
  required ProofRole role,
  required String cameraId,
  required String monitorId,
  required String cameraNonce,
  required String monitorNonce,
}) {
  final message = [
    'lullcam/2',
    role.name,
    cameraId,
    monitorId,
    cameraNonce,
    monitorNonce,
  ].join('|');
  final digest = Hmac(sha256, secret).convert(utf8.encode(message));
  return encodeBase64Url(digest.bytes);
}

/// Compares two strings in constant time, so response timing does not reveal
/// how many leading characters were right.
bool constantTimeEquals(String expected, String candidate) {
  var diff = expected.length ^ candidate.length;
  for (var i = 0; i < expected.length; i++) {
    final c = i < candidate.length ? candidate.codeUnitAt(i) : 0;
    diff |= expected.codeUnitAt(i) ^ c;
  }
  return diff == 0;
}

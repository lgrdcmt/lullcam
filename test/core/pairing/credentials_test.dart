import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/pairing/credentials.dart';

void main() {
  test('ids, nonces and secrets have the expected size', () {
    expect(decodeBase64Url(generateDeviceId()), hasLength(idLength));
    expect(decodeBase64Url(generateNonce()), hasLength(idLength));
    expect(generateSecret(), hasLength(secretLength));
    expect(generateDeviceId(), isNot(contains('=')));
  });

  test('base64url round trip without padding', () {
    for (var length = 0; length < 40; length++) {
      final bytes = randomBytes(length, Random(length));
      expect(decodeBase64Url(encodeBase64Url(bytes)), bytes);
    }
  });

  group('proof', () {
    final secret = List<int>.generate(32, (i) => i);
    String proof({
      List<int>? key,
      ProofRole role = ProofRole.monitor,
      String cameraId = 'cam',
      String monitorId = 'mon',
      String cameraNonce = 'cn',
      String monitorNonce = 'mn',
    }) => computeProof(
      secret: key ?? secret,
      role: role,
      cameraId: cameraId,
      monitorId: monitorId,
      cameraNonce: cameraNonce,
      monitorNonce: monitorNonce,
    );

    test('is deterministic', () {
      expect(proof(), proof());
      expect(decodeBase64Url(proof()), hasLength(32));
    });

    test('changes with every input', () {
      final base = proof();
      expect(proof(key: generateSecret()), isNot(base));
      expect(proof(role: ProofRole.camera), isNot(base));
      expect(proof(cameraId: 'other'), isNot(base));
      expect(proof(monitorId: 'other'), isNot(base));
      expect(proof(cameraNonce: 'other'), isNot(base));
      expect(proof(monitorNonce: 'other'), isNot(base));
    });

    test('matches a known HMAC-SHA256 value', () {
      // HMAC-SHA256(key = 0x00..0x1f, "lullcam/2|monitor|cam|mon|cn|mn").
      expect(proof(), 'fLQncEzQvUCYNsJ1Naok-wdwcQGaqqNJtDrtMbvQdZk');
    });
  });

  test('constantTimeEquals', () {
    expect(constantTimeEquals('abc', 'abc'), isTrue);
    expect(constantTimeEquals('abc', 'abd'), isFalse);
    expect(constantTimeEquals('abc', 'ab'), isFalse);
    expect(constantTimeEquals('ab', 'abc'), isFalse);
    expect(constantTimeEquals('', ''), isTrue);
  });
}

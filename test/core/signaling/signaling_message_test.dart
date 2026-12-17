import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/signaling/signaling_message.dart';

void main() {
  group('round trip', () {
    final messages = <SignalingMessage>[
      const WelcomeMessage(name: 'Quarto do bebê', proof: 'p'),
      const WelcomeMessage(name: 'Quarto do bebê', proof: 'p', secret: 's'),
      const ChallengeMessage(cameraId: 'cam', nonce: 'n'),
      const ErrorMessage(
        code: SignalingErrorCode.locked,
        message: 'Too many wrong PINs',
        retryAfter: Duration(seconds: 30),
      ),
      const ErrorMessage(code: SignalingErrorCode.invalidPin),
      const OfferMessage('v=0\r\no=- 1 2 IN IP4 127.0.0.1\r\n'),
      const AnswerMessage('v=0\r\n'),
      const IceCandidateMessage(
        candidate: 'candidate:1 1 udp 2122260223 192.168.0.10 54321 typ host',
        sdpMid: '0',
        sdpMLineIndex: 0,
      ),
      const IceCandidateMessage(candidate: 'candidate:2'),
      const ByeMessage(),
    ];

    for (final message in messages) {
      test(message.type, () {
        expect(SignalingMessage.decode(message.encode()), message);
      });
    }

    test('hello with PIN', () {
      const hello = HelloMessage(
        pin: '012345',
        name: 'iPhone',
        deviceId: 'dev',
        nonce: 'n',
      );
      final decoded = SignalingMessage.decode(hello.encode()) as HelloMessage;
      expect(decoded.pin, '012345');
      expect(decoded.proof, isNull);
      expect(decoded.name, 'iPhone');
      expect(decoded.deviceId, 'dev');
      expect(decoded.nonce, 'n');
      expect(decoded.version, signalingProtocolVersion);
    });

    test('hello with proof', () {
      const hello = HelloMessage(
        proof: 'abc',
        name: 'iPhone',
        deviceId: 'dev',
        nonce: 'n',
      );
      final decoded = SignalingMessage.decode(hello.encode()) as HelloMessage;
      expect(decoded.pin, isNull);
      expect(decoded.proof, 'abc');
    });
  });

  test('hello and welcome do not leak secrets in toString', () {
    expect(
      const HelloMessage(
        pin: '987654',
        name: 'iPhone',
        deviceId: 'd',
        nonce: 'n',
      ).toString(),
      isNot(contains('987654')),
    );
    expect(
      const HelloMessage(
        proof: 'secret-proof',
        name: 'iPhone',
        deviceId: 'd',
        nonce: 'n',
      ).toString(),
      isNot(contains('secret-proof')),
    );
    expect(
      const WelcomeMessage(
        name: 'x',
        proof: 'p',
        secret: 'top-secret',
      ).toString(),
      isNot(contains('top-secret')),
    );
  });

  test('unknown error codes decode as unknown', () {
    final message = SignalingMessage.decode(
      '{"type":"error","code":"from_the_future"}',
    );
    expect((message as ErrorMessage).code, SignalingErrorCode.unknown);
  });

  group('decode rejects', () {
    final invalid = {
      'invalid JSON': '{',
      'a non-object': '[1,2]',
      'a missing type': '{"sdp":"x"}',
      'an unknown type': '{"type":"hack"}',
      'a missing field': '{"type":"offer"}',
      'a wrong field type':
          '{"type":"hello","version":"1","pin":"1","name":"a"}',
      'a wrong optional field':
          '{"type":"candidate","candidate":"c","sdpMLineIndex":"0"}',
    };
    invalid.forEach((label, raw) {
      test(label, () {
        expect(
          () => SignalingMessage.decode(raw),
          throwsA(isA<FormatException>()),
        );
      });
    });
  });
}

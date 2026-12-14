import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/signaling/pin.dart';

void main() {
  group('generatePin', () {
    test('always returns 6 digits', () {
      final random = Random(42);
      for (var i = 0; i < 1000; i++) {
        expect(isValidPinFormat(generatePin(random)), isTrue);
      }
    });

    test('keeps leading zeros', () {
      final random = Random(1);
      final pins = List.generate(5000, (_) => generatePin(random));
      expect(pins.any((p) => p.startsWith('0')), isTrue);
      expect(pins.every((p) => p.length == pinLength), isTrue);
    });
  });

  group('isValidPinFormat', () {
    test('accepts 6 ASCII digits', () {
      expect(isValidPinFormat('000000'), isTrue);
      expect(isValidPinFormat('123456'), isTrue);
    });

    test('rejects anything else', () {
      for (final pin in [
        '',
        '12345',
        '1234567',
        '12a456',
        ' 123456',
        '١٢٣٤٥٦',
      ]) {
        expect(isValidPinFormat(pin), isFalse, reason: pin);
      }
    });
  });

  group('pinsMatch', () {
    test('matches equal PINs only', () {
      expect(pinsMatch('123456', '123456'), isTrue);
      expect(pinsMatch('123456', '123457'), isFalse);
      expect(pinsMatch('123456', '12345'), isFalse);
      expect(pinsMatch('123456', '1234567'), isFalse);
      expect(pinsMatch('123456', ''), isFalse);
    });
  });

  group('PinAttemptGuard', () {
    late DateTime now;
    late PinAttemptGuard guard;

    setUp(() {
      now = DateTime(2026);
      guard = PinAttemptGuard(
        maxFailures: 3,
        lockDuration: const Duration(seconds: 30),
        maxLockDuration: const Duration(seconds: 100),
        clock: () => now,
      );
    });

    void fail(int times) {
      for (var i = 0; i < times; i++) {
        guard.recordFailure();
      }
    }

    test('locks after maxFailures wrong PINs', () {
      fail(2);
      expect(guard.isLocked, isFalse);
      fail(1);
      expect(guard.remainingLock, const Duration(seconds: 30));
    });

    test('unlocks when the lock expires', () {
      fail(3);
      now = now.add(const Duration(seconds: 29));
      expect(guard.remainingLock, const Duration(seconds: 1));
      now = now.add(const Duration(seconds: 1));
      expect(guard.isLocked, isFalse);
    });

    test('doubles each new lock up to the maximum', () {
      fail(3);
      now = now.add(const Duration(seconds: 30));
      fail(3);
      expect(guard.remainingLock, const Duration(seconds: 60));
      now = now.add(const Duration(seconds: 60));
      fail(3);
      expect(guard.remainingLock, const Duration(seconds: 100));
    });

    test('a right PIN resets the counters', () {
      fail(2);
      guard.recordSuccess();
      fail(2);
      expect(guard.isLocked, isFalse);
      fail(1);
      expect(guard.remainingLock, const Duration(seconds: 30));
    });
  });
}

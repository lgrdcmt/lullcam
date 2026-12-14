import 'dart:math';

/// Number of digits of the pairing PIN.
const int pinLength = 6;

final RegExp _pinPattern = RegExp('^[0-9]{$pinLength}\$');

/// Generates a random 6 digit PIN using a cryptographically secure source.
String generatePin([Random? random]) {
  final source = random ?? Random.secure();
  final buffer = StringBuffer();
  for (var i = 0; i < pinLength; i++) {
    buffer.write(source.nextInt(10));
  }
  return buffer.toString();
}

/// Whether [pin] is exactly 6 ASCII digits.
bool isValidPinFormat(String pin) => _pinPattern.hasMatch(pin);

/// Compares two PINs in constant time, so response timing does not reveal
/// how many leading digits were right.
bool pinsMatch(String expected, String candidate) {
  var diff = expected.length ^ candidate.length;
  for (var i = 0; i < expected.length; i++) {
    final c = i < candidate.length ? candidate.codeUnitAt(i) : 0;
    diff |= expected.codeUnitAt(i) ^ c;
  }
  return diff == 0;
}

/// Limits PIN guessing on the camera.
///
/// After [maxFailures] wrong PINs in a row, every attempt is refused for
/// [lockDuration]. Each new lock doubles the duration, up to [maxLockDuration].
/// A right PIN resets everything.
///
/// The counter is global (not per IP address) because on a home Wi-Fi an
/// attacker can easily change addresses. The cost is that someone guessing
/// can delay a legitimate pairing, which is acceptable on a local network.
class PinAttemptGuard {
  PinAttemptGuard({
    this.maxFailures = 5,
    this.lockDuration = const Duration(seconds: 30),
    this.maxLockDuration = const Duration(minutes: 15),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final int maxFailures;
  final Duration lockDuration;
  final Duration maxLockDuration;
  final DateTime Function() _clock;

  int _failures = 0;
  int _locks = 0;
  DateTime? _lockedUntil;

  /// How long until attempts are allowed again, or `null` if not locked.
  Duration? get remainingLock {
    final until = _lockedUntil;
    if (until == null) return null;
    final remaining = until.difference(_clock());
    if (remaining <= Duration.zero) {
      _lockedUntil = null;
      return null;
    }
    return remaining;
  }

  /// Whether attempts are currently refused.
  bool get isLocked => remainingLock != null;

  /// Records a wrong PIN and locks the guard if the limit was reached.
  void recordFailure() {
    _failures++;
    if (_failures >= maxFailures) {
      _failures = 0;
      final factor = 1 << min(_locks, 20);
      final duration = lockDuration * factor;
      _lockedUntil = _clock().add(
        duration > maxLockDuration ? maxLockDuration : duration,
      );
      _locks++;
    }
  }

  /// Records a right PIN.
  void recordSuccess() {
    _failures = 0;
    _locks = 0;
    _lockedUntil = null;
  }
}

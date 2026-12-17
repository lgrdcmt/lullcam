import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/signaling/signaling.dart';
import 'package:lullcam/features/monitor/reconnect_policy.dart';

void main() {
  test('waits 5 s, 10 s, then 30 s forever', () {
    final backoff = ReconnectBackoff();
    expect(
      [for (var i = 0; i < 5; i++) backoff.next().inSeconds],
      [5, 10, 30, 30, 30],
    );
    expect(backoff.attempt, 5);
  });

  test('reset starts over at 5 s', () {
    final backoff = ReconnectBackoff()
      ..next()
      ..next()
      ..reset();
    expect(backoff.attempt, 0);
    expect(backoff.next(), const Duration(seconds: 5));
  });

  test('retries network failures but not a wrong PIN', () {
    expect(shouldRetryAfter(SignalingErrorCode.unreachable), isTrue);
    expect(shouldRetryAfter(SignalingErrorCode.timeout), isTrue);
    expect(shouldRetryAfter(SignalingErrorCode.invalidPin), isFalse);
    expect(shouldRetryAfter(SignalingErrorCode.locked), isFalse);
    expect(shouldRetryAfter(SignalingErrorCode.unsupportedVersion), isFalse);
  });

  test('stops retrying when the camera forgot this monitor', () {
    expect(shouldRetryAfter(SignalingErrorCode.notPaired), isFalse);
    expect(shouldRetryAfter(SignalingErrorCode.invalidProof), isFalse);
    // Maybe another device got the old address: mDNS may find the camera.
    expect(shouldRetryAfter(SignalingErrorCode.wrongCamera), isTrue);
  });

  test('reconnects after the camera closes, but not after being replaced', () {
    expect(shouldReconnectAfter(SignalingDisconnectReason.bye), isTrue);
    expect(
      shouldReconnectAfter(SignalingDisconnectReason.connectionLost),
      isTrue,
    );
    expect(
      shouldReconnectAfter(SignalingDisconnectReason.protocolError),
      isTrue,
    );
    expect(shouldReconnectAfter(SignalingDisconnectReason.replaced), isFalse);
    expect(
      shouldReconnectAfter(SignalingDisconnectReason.closedLocally),
      isFalse,
    );
  });
}

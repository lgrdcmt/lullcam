import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/signaling/signaling.dart';
import 'package:lullcam/features/monitor/monitor_messages.dart';

void main() {
  test('every pairing error has a message', () {
    for (final code in SignalingErrorCode.values) {
      expect(pairingErrorText(SignalingException(code)), isNotEmpty);
    }
  });

  test('lock message says when to try again', () {
    final text = pairingErrorText(
      const SignalingException(
        SignalingErrorCode.locked,
        null,
        Duration(seconds: 29, milliseconds: 500),
      ),
    );
    expect(text, contains('30 s'));
  });

  test('a lost connection says "Conexão perdida"', () {
    expect(
      disconnectText(SignalingDisconnectReason.connectionLost),
      'Conexão perdida',
    );
  });
}

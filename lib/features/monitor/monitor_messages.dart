import '../../core/signaling/signaling.dart';

/// Text shown when pairing fails, in Portuguese for the parent.
String pairingErrorText(SignalingException error) {
  switch (error.code) {
    case SignalingErrorCode.invalidPin:
      return 'PIN incorreto. Confira o número na tela da câmera.';
    case SignalingErrorCode.locked:
      final seconds = error.retryAfter?.inSeconds;
      return seconds == null
          ? 'Muitas tentativas erradas. Aguarde e tente de novo.'
          : 'Muitas tentativas erradas. Tente de novo em ${seconds + 1} s.';
    case SignalingErrorCode.unreachable:
      return 'Câmera não encontrada. Confira o endereço e se os dois '
          'aparelhos estão no mesmo Wi-Fi.';
    case SignalingErrorCode.timeout:
      return 'A câmera não respondeu. Confira se ela está aberta e no '
          'mesmo Wi-Fi.';
    case SignalingErrorCode.unsupportedVersion:
      return 'A câmera usa outra versão do LullCam. Atualize os dois '
          'aparelhos.';
    case SignalingErrorCode.notPaired || SignalingErrorCode.invalidProof:
      return 'A câmera não reconhece mais este monitor. '
          'Pareie de novo com o QR code ou o PIN.';
    case SignalingErrorCode.wrongCamera:
      return 'Outro aparelho respondeu nesse endereço. Confira se a câmera '
          'está aberta e no mesmo Wi-Fi.';
    case SignalingErrorCode.protocolError ||
        SignalingErrorCode.replaced ||
        SignalingErrorCode.unknown:
      return 'Não foi possível conectar à câmera. Tente de novo.';
  }
}

/// Text shown when an established connection ends.
String disconnectText(SignalingDisconnectReason reason) {
  switch (reason) {
    case SignalingDisconnectReason.bye:
      return 'A câmera encerrou a transmissão.';
    case SignalingDisconnectReason.replaced:
      return 'Outro monitor se conectou a esta câmera.';
    case SignalingDisconnectReason.closedLocally:
      return 'Desconectado.';
    case SignalingDisconnectReason.protocolError ||
        SignalingDisconnectReason.connectionLost:
      return 'Conexão perdida';
  }
}

/// Media settings for v1: enough for a sleeping baby without heating the
/// device. See "Mídia" in CLAUDE.md.
abstract final class MediaConfig {
  static const int width = 640;
  static const int height = 480;
  static const int frameRate = 15;

  /// Name of the data channel the camera opens. Used later for sound events
  /// and the heartbeat.
  static const String dataChannelLabel = 'lullcam';

  /// `getUserMedia` constraints for the camera.
  ///
  /// [facingMode] is `environment` (back camera) or `user` (front camera).
  static Map<String, Object?> cameraConstraints({
    String facingMode = 'environment',
  }) => {
    'audio': {
      'echoCancellation': false,
      'noiseSuppression': false,
      'autoGainControl': false,
    },
    'video': {
      'facingMode': facingMode,
      'width': {'ideal': width},
      'height': {'ideal': height},
      'frameRate': {'ideal': frameRate, 'max': frameRate},
    },
  };

  /// Peer connection settings: local network only, so no STUN and no TURN.
  static const Map<String, Object?> peerConfiguration = {
    'iceServers': <Object?>[],
    'sdpSemantics': 'unified-plan',
  };
}

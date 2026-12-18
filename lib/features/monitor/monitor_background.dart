import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Keeps the monitor listening with the screen locked or another app open.
///
/// Swappable in tests, which have no platform side.
abstract interface class MonitorBackground {
  /// Called when the monitor starts watching a camera. Calling it again while
  /// active does nothing, so the reconnection loop can call it freely.
  Future<void> start();

  /// Called when the parent stops watching (Desconectar, Voltar, leaving).
  Future<void> stop();
}

/// [MonitorBackground] backed by native code in the app (`AppDelegate.swift`
/// and `MonitorService.kt`).
///
/// - **iOS:** the audio session stays active (it plays with the screen locked
///   and with the silent switch on), out of the loudspeaker and mixing with
///   other apps, and a silent loop keeps the app awake while the connection
///   is down, so the "Conexão perdida" alarm and the reconnection keep
///   running. flutter_webrtc is told not to touch the session meanwhile,
///   since it would deactivate it when the peer connection closes.
/// - **Android:** a foreground service of type `mediaPlayback`, with a
///   notification, a partial wake lock and a Wi-Fi lock.
class PlatformMonitorBackground implements MonitorBackground {
  static const _channel = MethodChannel(
    'io.github.lgrdcmt.lullcam/monitor_background',
  );

  bool _active = false;

  @override
  Future<void> start() async {
    if (_active) return;
    _active = true;
    try {
      if (Platform.isIOS) {
        // Before the native side takes over: flutter_webrtc only applies it
        // while it still manages the session. Also what WebRTC uses if it
        // configures the session again when the audio starts. Same values
        // as in AppDelegate.swift.
        await Helper.setAppleAudioConfiguration(
          AppleAudioConfiguration(
            appleAudioCategory: AppleAudioCategory.playAndRecord,
            appleAudioCategoryOptions: {
              AppleAudioCategoryOption.mixWithOthers,
              AppleAudioCategoryOption.defaultToSpeaker,
              AppleAudioCategoryOption.allowBluetoothA2DP,
            },
            appleAudioMode: AppleAudioMode.default_,
          ),
        );
      }
      await _channel.invokeMethod<void>('start');
    } on Object catch (e) {
      // The monitor still works with the app open.
      debugPrint('MonitorBackground.start failed: $e');
    }
  }

  @override
  Future<void> stop() async {
    if (!_active) return;
    _active = false;
    try {
      await _channel.invokeMethod<void>('stop');
      if (Platform.isIOS) {
        // Back to flutter_webrtc's default, which the camera mode uses.
        await Helper.setAppleAudioConfiguration(
          AppleAudioConfiguration(
            appleAudioCategory: AppleAudioCategory.playAndRecord,
            appleAudioCategoryOptions: {
              AppleAudioCategoryOption.allowBluetooth,
              AppleAudioCategoryOption.allowBluetoothA2DP,
              AppleAudioCategoryOption.allowAirPlay,
            },
            appleAudioMode: AppleAudioMode.voiceChat,
          ),
        );
      }
    } on Object catch (e) {
      debugPrint('MonitorBackground.stop failed: $e');
    }
  }
}

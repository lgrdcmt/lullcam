import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

/// Plays the monitor's alerts: noise in the baby's room, connection lost.
///
/// Each alert also vibrates. Swappable in tests, which have no audio.
abstract interface class AlertPlayer {
  /// The baby is making noise.
  Future<void> soundAlert();

  /// The camera stopped answering.
  Future<void> connectionLost();

  Future<void> dispose();
}

/// [AlertPlayer] with `just_audio`, playing the WAVs in `assets/sounds/`.
///
/// It must not touch the audio session: on iOS WebRTC owns it (and the
/// monitor is also playing the baby's audio), so the automatic session
/// handling of `just_audio` is turned off.
class JustAudioAlertPlayer implements AlertPlayer {
  static const _soundAsset = 'assets/sounds/sound_alert.wav';
  static const _lostAsset = 'assets/sounds/connection_lost.wav';

  AudioPlayer? _player;

  @override
  Future<void> soundAlert() => _play(_soundAsset);

  @override
  Future<void> connectionLost() => _play(_lostAsset);

  Future<void> _play(String asset) async {
    await HapticFeedback.vibrate();
    try {
      final player = _player ??= AudioPlayer(
        handleInterruptions: false,
        androidApplyAudioAttributes: false,
        handleAudioSessionActivation: false,
      );
      await player.stop();
      await player.setAsset(asset);
      // Not awaited: play() completes only when the sound ends.
      player.play().ignore();
    } on Object {
      // The vibration already went out: better than nothing.
    }
  }

  @override
  Future<void> dispose() async {
    await _player?.dispose();
    _player = null;
  }
}

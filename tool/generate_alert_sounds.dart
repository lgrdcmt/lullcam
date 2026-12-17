// Generates the monitor's alert sounds as small WAV files, so the repository
// has no third-party audio and the sounds can be tweaked in code.
//
// Run from the project root: dart run tool/generate_alert_sounds.dart
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

const _sampleRate = 22050;

void main() {
  // Soft two-note chime: the baby is making noise.
  _write('assets/sounds/sound_alert.wav', [
    ..._tone(880, 0.18, volume: 0.6),
    ..._silence(0.06),
    ..._tone(1175, 0.35, volume: 0.6),
  ]);
  // Three short, insistent beeps: the connection is lost.
  _write('assets/sounds/connection_lost.wav', [
    for (var i = 0; i < 3; i++) ...[
      ..._tone(1568, 0.16, volume: 0.9),
      ..._silence(0.1),
    ],
    ..._tone(1046, 0.4, volume: 0.9),
  ]);
}

/// A sine tone with a short fade in and out, so it does not click.
List<double> _tone(double frequency, double seconds, {required double volume}) {
  final count = (seconds * _sampleRate).round();
  const fade = 0.015 * _sampleRate;
  return List.generate(count, (i) {
    final envelope = math.min(1.0, math.min(i, count - i) / fade);
    return volume *
        envelope *
        math.sin(2 * math.pi * frequency * i / _sampleRate);
  });
}

List<double> _silence(double seconds) =>
    List.filled((seconds * _sampleRate).round(), 0.0);

/// 16-bit mono PCM WAV.
void _write(String path, List<double> samples) {
  final data = ByteData(44 + samples.length * 2);
  void ascii(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      data.setUint8(offset + i, text.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  data.setUint32(16, 16, Endian.little); // fmt chunk size
  data.setUint16(20, 1, Endian.little); // PCM
  data.setUint16(22, 1, Endian.little); // mono
  data.setUint32(24, _sampleRate, Endian.little);
  data.setUint32(28, _sampleRate * 2, Endian.little); // byte rate
  data.setUint16(32, 2, Endian.little); // block align
  data.setUint16(34, 16, Endian.little); // bits per sample
  ascii(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    final value = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    data.setInt16(44 + i * 2, value, Endian.little);
  }
  File(path).writeAsBytesSync(data.buffer.asUint8List());
  stdout.writeln('Wrote $path (${data.lengthInBytes} bytes)');
}

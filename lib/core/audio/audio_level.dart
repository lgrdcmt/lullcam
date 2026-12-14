import 'dart:math' as math;
import 'dart:typed_data';

/// Root mean square of 16-bit PCM samples, normalized to 0.0..1.0.
///
/// Use this when reading raw microphone samples. When using WebRTC's
/// `audioLevel` stat instead, the value is already on the same scale.
/// Returns 0.0 for an empty buffer.
double pcm16Rms(Int16List samples) {
  if (samples.isEmpty) return 0;
  var sumOfSquares = 0.0;
  for (final sample in samples) {
    sumOfSquares += sample * sample;
  }
  final rms = math.sqrt(sumOfSquares / samples.length) / 32768;
  return rms > 1 ? 1 : rms;
}

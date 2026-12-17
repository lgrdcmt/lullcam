import 'package:material_ui/material_ui.dart';

import '../../core/audio/sound_detection_config.dart';
import 'sound_settings.dart';

/// Bottom sheet to tune the noise alert. Calls [onChanged] when the parent
/// lets go of a slider, so the camera gets one update per change.
Future<void> showSoundSettingsSheet(
  BuildContext context, {
  required SoundDetectionConfig initial,
  required ValueChanged<SoundDetectionConfig> onChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => _SoundSettings(initial: initial, onChanged: onChanged),
  );
}

class _SoundSettings extends StatefulWidget {
  const _SoundSettings({required this.initial, required this.onChanged});

  final SoundDetectionConfig initial;
  final ValueChanged<SoundDetectionConfig> onChanged;

  @override
  State<_SoundSettings> createState() => _SoundSettingsState();
}

class _SoundSettingsState extends State<_SoundSettings> {
  static const _minSeconds = 0.5;
  static const _maxSeconds = 5.0;

  late SoundDetectionConfig _config = widget.initial;
  late int _sensitivity = Sensitivity.fromThreshold(_config.threshold);
  late double _seconds = (_config.minDuration.inMilliseconds / 1000).clamp(
    _minSeconds,
    _maxSeconds,
  );

  void _commit() {
    _config = _config.copyWith(
      threshold: Sensitivity.toThreshold(_sensitivity),
      minDuration: Duration(milliseconds: (_seconds * 1000).round()),
    );
    widget.onChanged(_config);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Alerta de barulho', style: textTheme.titleLarge),
            const SizedBox(height: 16),
            Text('Sensibilidade: $_sensitivity', style: textTheme.titleSmall),
            Text(
              'Mais alto avisa até com resmungos. Mais baixo só com choro '
              'forte.',
              style: textTheme.bodySmall,
            ),
            Slider(
              key: const Key('sound-sensitivity'),
              value: _sensitivity.toDouble(),
              min: Sensitivity.min.toDouble(),
              max: Sensitivity.max.toDouble(),
              divisions: Sensitivity.max - Sensitivity.min,
              label: '$_sensitivity',
              onChanged: (v) => setState(() => _sensitivity = v.round()),
              onChangeEnd: (_) => _commit(),
            ),
            const SizedBox(height: 8),
            Text(
              'Avisar depois de ${_formatSeconds(_seconds)} de barulho',
              style: textTheme.titleSmall,
            ),
            Slider(
              key: const Key('sound-min-duration'),
              value: _seconds,
              min: _minSeconds,
              max: _maxSeconds,
              divisions: ((_maxSeconds - _minSeconds) * 2).round(),
              label: _formatSeconds(_seconds),
              onChanged: (v) => setState(() => _seconds = v),
              onChangeEnd: (_) => _commit(),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatSeconds(double seconds) {
    final text = seconds == seconds.roundToDouble()
        ? seconds.toStringAsFixed(0)
        : seconds.toStringAsFixed(1).replaceAll('.', ',');
    return '$text s';
  }
}

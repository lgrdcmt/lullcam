import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/audio/sound_detection_config.dart';
import 'sound_settings.dart';

/// Bottom sheet to tune the noise alert. Calls [onChanged] when the parent
/// lets go of a slider, so the camera gets one update per change.
///
/// With [levels] (the camera's microphone, live), it shows a meter with the
/// alert line, so the parent can see what each sensitivity means.
Future<void> showSoundSettingsSheet(
  BuildContext context, {
  required SoundDetectionConfig initial,
  required ValueChanged<SoundDetectionConfig> onChanged,
  Stream<double>? levels,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) =>
        _SoundSettings(initial: initial, onChanged: onChanged, levels: levels),
  );
}

class _SoundSettings extends StatefulWidget {
  const _SoundSettings({
    required this.initial,
    required this.onChanged,
    required this.levels,
  });

  final SoundDetectionConfig initial;
  final ValueChanged<SoundDetectionConfig> onChanged;
  final Stream<double>? levels;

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

  StreamSubscription<double>? _levelSub;
  double? _level;

  @override
  void initState() {
    super.initState();
    _levelSub = widget.levels?.listen((level) {
      if (mounted) setState(() => _level = level);
    });
  }

  @override
  void dispose() {
    unawaited(_levelSub?.cancel());
    super.dispose();
  }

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
            if (widget.levels != null) ...[
              _LevelMeter(
                level: _level,
                threshold: Sensitivity.toThreshold(_sensitivity),
              ),
              const SizedBox(height: 4),
              Text(
                _level == null
                    ? 'Aguardando o som da câmera…'
                    : 'Som no quarto agora. Passando da linha por '
                          '${_formatSeconds(_seconds)}, o monitor avisa.',
                style: textTheme.bodySmall,
              ),
            ],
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

/// Live microphone level with a line at the alert threshold.
///
/// Uses a log scale (like the sensitivity slider), from 0.005 to 1.0, so a
/// quiet room still moves the bar.
class _LevelMeter extends StatelessWidget {
  const _LevelMeter({required this.level, required this.threshold});

  final double? level;
  final double threshold;

  static const double _floor = 0.005;

  static double position(double value) {
    if (value <= _floor) return 0;
    return (math.log(value / _floor) / math.log(1 / _floor)).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final level = this.level ?? 0;
    final loud = level >= threshold;
    return SizedBox(
      key: const Key('sound-level-meter'),
      height: 16,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return Stack(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: width * position(level),
                decoration: BoxDecoration(
                  color: loud ? colors.tertiary : colors.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              Positioned(
                left: (width * position(threshold) - 1).clamp(0, width - 2),
                top: 0,
                bottom: 0,
                child: Container(width: 2, color: colors.onSurface),
              ),
            ],
          );
        },
      ),
    );
  }
}

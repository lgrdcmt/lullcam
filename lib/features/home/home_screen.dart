import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';

/// First screen: the user picks what this device will be.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 24),
              Text(
                'LullCam',
                style: textTheme.headlineLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Como este aparelho vai ser usado?',
                style: textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              Expanded(
                child: _ModeButton(
                  key: const Key('mode-camera'),
                  icon: Icons.videocam_outlined,
                  title: 'Câmera',
                  subtitle: 'Fica no quarto do bebê',
                  onPressed: () =>
                      Navigator.of(context).pushNamed(AppRoutes.camera),
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: _ModeButton(
                  key: const Key('mode-monitor'),
                  icon: Icons.phone_iphone,
                  title: 'Monitor',
                  subtitle: 'Fica com você',
                  onPressed: () =>
                      Navigator.of(context).pushNamed(AppRoutes.monitor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onPressed,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return FilledButton.tonal(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 64),
          const SizedBox(height: 12),
          Text(title, style: textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(subtitle, style: textTheme.bodyMedium),
        ],
      ),
    );
  }
}

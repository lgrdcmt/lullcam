import 'package:material_ui/material_ui.dart';

abstract final class LullCamTheme {
  static const Color _seed = Color(0xFF6C7BD9);

  static ThemeData dark() => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
    ),
    scaffoldBackgroundColor: const Color(0xFF0B0D14),
  );

  static ThemeData light() =>
      ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: _seed));
}

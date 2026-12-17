import 'package:material_ui/material_ui.dart';

import 'routes.dart';
import 'services.dart';
import 'theme.dart';

class LullCamApp extends StatelessWidget {
  const LullCamApp({super.key, this.services});

  /// Defaults to [AppServices.platform]; tests pass fakes.
  final AppServices? services;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LullCam',
      debugShowCheckedModeBanner: false,
      theme: LullCamTheme.light(),
      darkTheme: LullCamTheme.dark(),
      // Dark is the default: the app is mostly used at night.
      themeMode: ThemeMode.dark,
      initialRoute: AppRoutes.home,
      routes: AppRoutes.table(services ?? AppServices.platform()),
    );
  }
}

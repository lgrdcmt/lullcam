import 'package:material_ui/material_ui.dart';

import 'routes.dart';
import 'theme.dart';

class LullCamApp extends StatelessWidget {
  const LullCamApp({super.key});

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
      routes: AppRoutes.table,
    );
  }
}

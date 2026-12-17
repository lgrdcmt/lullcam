import 'package:material_ui/material_ui.dart';

import '../features/camera/camera_screen.dart';
import '../features/home/home_screen.dart';
import '../features/monitor/monitor_screen.dart';
import 'services.dart';

abstract final class AppRoutes {
  static const String home = '/';
  static const String camera = '/camera';
  static const String monitor = '/monitor';

  static Map<String, WidgetBuilder> table(AppServices services) => {
    home: (_) => const HomeScreen(),
    camera: (_) => CameraScreen(services: services),
    monitor: (_) => MonitorScreen(services: services),
  };
}

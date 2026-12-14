import 'package:material_ui/material_ui.dart';

import '../features/camera/camera_screen.dart';
import '../features/home/home_screen.dart';
import '../features/monitor/monitor_screen.dart';

abstract final class AppRoutes {
  static const String home = '/';
  static const String camera = '/camera';
  static const String monitor = '/monitor';

  static final Map<String, WidgetBuilder> table = {
    home: (_) => const HomeScreen(),
    camera: (_) => const CameraScreen(),
    monitor: (_) => const MonitorScreen(),
  };
}

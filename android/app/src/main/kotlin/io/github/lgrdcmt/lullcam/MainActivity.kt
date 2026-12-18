package io.github.lgrdcmt.lullcam

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Dart side: lib/features/monitor/monitor_background.dart
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MonitorService.CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    askForNotifications()
                    MonitorService.start(this)
                    result.success(null)
                }
                "stop" -> {
                    MonitorService.stop(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /// Android 13+ hides the service's notification without this. The service
    /// runs either way, so a "no" is fine.
    private fun askForNotifications() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }
    }
}

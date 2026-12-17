import 'dart:async';
import 'dart:convert';

import '../signaling/signaling_server.dart';
import 'credentials.dart';
import 'key_value_store.dart';

/// A monitor the camera has paired with.
class PairedMonitor {
  const PairedMonitor({
    required this.id,
    required this.name,
    required this.secret,
    required this.pairedAt,
  });

  final String id;
  final String name;
  final List<int> secret;
  final DateTime pairedAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'secret': encodeBase64Url(secret),
    'pairedAt': pairedAt.toUtc().toIso8601String(),
  };

  static PairedMonitor fromJson(Map<String, Object?> json) => PairedMonitor(
    id: json['id']! as String,
    name: json['name']! as String,
    secret: decodeBase64Url(json['secret']! as String),
    pairedAt: DateTime.parse(json['pairedAt']! as String).toLocal(),
  );
}

/// What the camera remembers between openings: its own id, the port it used
/// last time and the monitors it paired with.
///
/// Changes are kept in memory at once and saved in the background, in order.
class CameraPairings implements PairedMonitors {
  CameraPairings._(this._store, this.cameraId, this._lastPort, this._monitors);

  static const storageKey = 'lullcam.camera.v1';

  final KeyValueStore _store;

  /// Stable id of this camera, announced over mDNS and in the QR code.
  final String cameraId;

  int? _lastPort;
  final Map<String, PairedMonitor> _monitors;
  Future<void> _saving = Future.value();

  /// Loads what was saved, or starts fresh with a new camera id. A corrupt
  /// document also starts fresh, so the camera always opens. Throws if the
  /// storage cannot be read.
  static Future<CameraPairings> load(KeyValueStore store) async {
    // A failed read is not "nothing saved": let it throw rather than start
    // fresh and overwrite the pairings (e.g. Keychain locked after a reboot).
    final raw = await store.read(storageKey);
    try {
      if (raw != null) {
        final json = jsonDecode(raw) as Map<String, Object?>;
        final monitors = [
          for (final m in json['monitors']! as List<Object?>)
            PairedMonitor.fromJson(m! as Map<String, Object?>),
        ];
        return CameraPairings._(
          store,
          json['cameraId']! as String,
          json['port'] as int?,
          {for (final m in monitors) m.id: m},
        );
      }
    } on Object {
      // Corrupt document: fall through and start fresh.
    }
    final fresh = CameraPairings._(store, generateDeviceId(), null, {});
    await fresh._save();
    return fresh;
  }

  /// Port the signaling server used last time, to try it again first: if the
  /// camera keeps its IP and port, monitors find it even without mDNS.
  int? get lastPort => _lastPort;

  set lastPort(int? port) {
    if (port == _lastPort) return;
    _lastPort = port;
    unawaited(_save());
  }

  /// Paired monitors, oldest first.
  List<PairedMonitor> get monitors =>
      _monitors.values.toList()
        ..sort((a, b) => a.pairedAt.compareTo(b.pairedAt));

  @override
  List<int>? secretFor(String monitorId) => _monitors[monitorId]?.secret;

  @override
  List<int> pair(String monitorId, String name) {
    final monitor = PairedMonitor(
      id: monitorId,
      name: name,
      secret: generateSecret(),
      pairedAt: DateTime.now(),
    );
    _monitors[monitorId] = monitor;
    unawaited(_save());
    return monitor.secret;
  }

  /// Forgets [monitorId]: it will need the PIN or the QR code again.
  Future<void> forget(String monitorId) {
    _monitors.remove(monitorId);
    return _save();
  }

  /// Completes when everything changed so far is saved.
  Future<void> get saved => _saving;

  Future<void> _save() {
    final json = jsonEncode({
      'cameraId': cameraId,
      'port': _lastPort,
      'monitors': [for (final m in _monitors.values) m.toJson()],
    });
    return _saving = _saving
        .then((_) => _store.write(storageKey, json))
        .catchError((Object _) {
          // Nothing better to do: the pairing still works until the camera
          // closes, and the monitor can pair again with the PIN.
        });
  }
}

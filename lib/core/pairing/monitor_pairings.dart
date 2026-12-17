import 'dart:async';
import 'dart:convert';

import 'credentials.dart';
import 'key_value_store.dart';

/// A camera the monitor has paired with, and where it was last seen.
class PairedCamera {
  const PairedCamera({
    required this.id,
    required this.name,
    required this.secret,
    required this.host,
    required this.port,
    required this.pairedAt,
    this.lastConnectedAt,
  });

  final String id;
  final String name;
  final List<int> secret;

  /// Last address that worked. mDNS may find a newer one.
  final String host;
  final int port;
  final DateTime pairedAt;
  final DateTime? lastConnectedAt;

  PairedCamera copyWith({
    String? name,
    List<int>? secret,
    String? host,
    int? port,
    DateTime? lastConnectedAt,
  }) => PairedCamera(
    id: id,
    name: name ?? this.name,
    secret: secret ?? this.secret,
    host: host ?? this.host,
    port: port ?? this.port,
    pairedAt: pairedAt,
    lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'secret': encodeBase64Url(secret),
    'host': host,
    'port': port,
    'pairedAt': pairedAt.toUtc().toIso8601String(),
    'lastConnectedAt': lastConnectedAt?.toUtc().toIso8601String(),
  };

  static PairedCamera fromJson(Map<String, Object?> json) => PairedCamera(
    id: json['id']! as String,
    name: json['name']! as String,
    secret: decodeBase64Url(json['secret']! as String),
    host: json['host']! as String,
    port: json['port']! as int,
    pairedAt: DateTime.parse(json['pairedAt']! as String).toLocal(),
    lastConnectedAt: switch (json['lastConnectedAt']) {
      final String at => DateTime.parse(at).toLocal(),
      _ => null,
    },
  );
}

/// What the monitor remembers: its own id and the cameras it paired with.
///
/// Changes are kept in memory at once and saved in the background, in order.
class MonitorPairings {
  MonitorPairings._(this._store, this.deviceId, this._cameras);

  static const storageKey = 'lullcam.monitor.v1';

  final KeyValueStore _store;

  /// Stable id of this monitor, sent to cameras when pairing.
  final String deviceId;

  final Map<String, PairedCamera> _cameras;
  Future<void> _saving = Future.value();

  /// Loads what was saved, or starts fresh with a new device id. Throws if
  /// the storage cannot be read.
  static Future<MonitorPairings> load(KeyValueStore store) async {
    // A failed read is not "nothing saved": let it throw rather than start
    // fresh and overwrite the pairings (e.g. Keychain locked after a reboot).
    final raw = await store.read(storageKey);
    try {
      if (raw != null) {
        final json = jsonDecode(raw) as Map<String, Object?>;
        final cameras = [
          for (final c in json['cameras']! as List<Object?>)
            PairedCamera.fromJson(c! as Map<String, Object?>),
        ];
        return MonitorPairings._(store, json['deviceId']! as String, {
          for (final c in cameras) c.id: c,
        });
      }
    } on Object {
      // Corrupt document: fall through and start fresh.
    }
    final fresh = MonitorPairings._(store, generateDeviceId(), {});
    await fresh._save();
    return fresh;
  }

  /// Paired cameras, most recently used first.
  List<PairedCamera> get cameras {
    DateTime lastUse(PairedCamera c) => c.lastConnectedAt ?? c.pairedAt;
    return _cameras.values.toList()
      ..sort((a, b) => lastUse(b).compareTo(lastUse(a)));
  }

  PairedCamera? byId(String cameraId) => _cameras[cameraId];

  /// Saves a new pairing, or the new address of a known camera.
  Future<void> save(PairedCamera camera) {
    _cameras[camera.id] = camera;
    return _save();
  }

  /// Forgets [cameraId]: it will need the PIN or the QR code again.
  Future<void> forget(String cameraId) {
    _cameras.remove(cameraId);
    return _save();
  }

  /// Completes when everything changed so far is saved.
  Future<void> get saved => _saving;

  Future<void> _save() {
    final json = jsonEncode({
      'deviceId': deviceId,
      'cameras': [for (final c in _cameras.values) c.toJson()],
    });
    return _saving = _saving
        .then((_) => _store.write(storageKey, json))
        .catchError((Object _) {});
  }
}

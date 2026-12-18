import 'dart:async';
import 'dart:io';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/services.dart';
import '../../core/audio/sound_detection_config.dart';
import '../../core/audio/sound_event.dart';
import '../../core/pairing/monitor_pairings.dart';
import '../../core/pairing/pairing_link.dart';
import '../../core/signaling/signaling.dart';
import '../../core/webrtc/monitor_session.dart';
import '../../core/webrtc/webrtc_peer.dart';
import '../pairing/camera_discovery.dart';
import '../pairing/forget_dialog.dart';
import '../pairing/pairing_dialogs.dart';
import '../pairing/qr_scan_screen.dart';
import 'alert_player.dart';
import 'monitor_background.dart';
import 'monitor_messages.dart';
import 'reconnect_policy.dart';
import 'sound_settings.dart';
import 'sound_settings_sheet.dart';

/// Monitor mode: lists the paired cameras and the ones found on the network,
/// pairs once (QR code, PIN or typed address), then watches and listens.
///
/// A paired camera reconnects with its saved secret, at the address mDNS
/// finds or the last one that worked, without the PIN.
///
/// Alerts with sound and vibration when the camera hears the baby, and when
/// the connection is lost (repeating until it is back or silenced).
///
/// While watching a camera, keeps listening and alerting with the screen
/// locked or the app in the background ([MonitorBackground]).
class MonitorScreen extends StatefulWidget {
  const MonitorScreen({super.key, required this.services});

  final AppServices services;

  @override
  State<MonitorScreen> createState() => _MonitorScreenState();
}

class _MonitorScreenState extends State<MonitorScreen> {
  MonitorPairings? _pairings;
  String? _loadError;
  late final CameraDiscovery _discovery = widget.services.createDiscovery();
  StreamSubscription<List<DiscoveredCamera>>? _foundSub;
  List<DiscoveredCamera> _found = const [];

  final _renderer = RTCVideoRenderer();
  bool _rendererReady = false;

  bool _connecting = false;

  /// Name of the camera being opened from the list, for the progress line.
  String? _connectingTo;
  String? _error;
  MonitorSession? _session;
  StreamSubscription<MonitorSessionState>? _states;
  StreamSubscription<MediaStream>? _streams;
  MonitorSessionState? _state;

  /// The paired camera on screen (connected or reconnecting).
  PairedCamera? _target;

  // Automatic reconnection after "Conexão perdida".
  final _backoff = ReconnectBackoff();
  Timer? _retryTimer;
  Timer? _countdown;
  DateTime? _retryAt;

  /// Why automatic reconnection stopped, e.g. the camera forgot this monitor.
  String? _retryStopped;

  /// Active from the first connection attempt until the parent stops
  /// watching, including while reconnecting.
  late final MonitorBackground _background = widget.services
      .createMonitorBackground();

  // Alerts.
  late final AlertPlayer _alerts = widget.services.createAlertPlayer();
  late final _soundSettings = SoundSettingsStore(widget.services.store);
  SoundDetectionConfig _soundConfig = SoundDetectionConfig();
  StreamSubscription<SoundEvent>? _sounds;

  /// When the camera last heard the baby, shown until dismissed.
  DateTime? _lastSoundAt;

  /// The loss being recovered from. While reconnecting, the "Conexão
  /// perdida" screen stays up (with its Silenciar button) instead of a
  /// spinner over the last video frame.
  MonitorDisconnected? _lost;

  /// Repeats the "connection lost" alarm while the connection is down.
  Timer? _lostAlarm;
  bool _lostAlarmSilenced = false;

  /// How often the "connection lost" alarm repeats.
  static const _lostAlarmRepeat = Duration(seconds: 30);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_loadSoundSettings());
    _foundSub = _discovery.cameras.listen(_onFound);
    unawaited(_discovery.start());
  }

  Future<void> _load() async {
    try {
      final pairings = await MonitorPairings.load(widget.services.store);
      if (mounted) setState(() => _pairings = pairings);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _loadError =
              'Não foi possível ler as câmeras pareadas. Desbloqueie o '
              'aparelho e abra o monitor de novo.\n\n$e';
        });
      }
    }
  }

  Future<void> _loadSoundSettings() async {
    final config = await _soundSettings.load();
    if (!mounted) return;
    _soundConfig = config;
    _session?.soundConfig = config;
  }

  void _onFound(List<DiscoveredCamera> cameras) {
    if (!mounted) return;
    setState(() => _found = cameras);
    // The camera came back (e.g. reopened): no need to wait for the timer.
    final target = _target;
    if (target != null &&
        _retryTimer != null &&
        !_connecting &&
        cameras.any((c) => c.id == target.id)) {
      unawaited(_connectTo(target, retry: true));
    }
  }

  DiscoveredCamera? _foundById(String id) =>
      _found.where((c) => c.id == id).firstOrNull;

  /// Connects to a paired camera with its secret.
  Future<void> _connectTo(PairedCamera camera, {bool retry = false}) {
    final latest = _pairings?.byId(camera.id) ?? camera;
    final found = _foundById(latest.id);
    return _open(
      host: found?.host ?? latest.host,
      port: found?.port ?? latest.port,
      auth: SecretAuth(latest.secret),
      expectedCameraId: latest.id,
      label: latest.name,
      retry: retry,
    );
  }

  /// Pairs with a new camera using the PIN, then stays connected.
  Future<void> _pairWith({
    required String host,
    required int port,
    required String pin,
    String? cameraId,
    String? label,
  }) {
    return _open(
      host: host,
      port: port,
      auth: PinAuth(pin),
      expectedCameraId: cameraId,
      label: label ?? 'câmera',
      retry: false,
    );
  }

  /// [retry] is true for reconnecting from the "Conexão perdida" screen,
  /// which stays up while trying, instead of going back to the list.
  Future<void> _open({
    required String host,
    required int port,
    required MonitorAuth auth,
    required String? expectedCameraId,
    required String label,
    required bool retry,
  }) async {
    final pairings = _pairings;
    if (pairings == null || (_connecting && !retry)) return;
    _cancelRetry();
    if (!retry) _backoff.reset();

    setState(() {
      _connecting = true;
      _connectingTo = label;
      _error = null;
      _retryStopped = null;
    });
    await _hangUp();
    // Before the peer connection: on iOS it sets up the audio session.
    await _background.start();

    SignalingClient? client;
    try {
      if (!_rendererReady) {
        await _renderer.initialize();
        _rendererReady = true;
      }
      client = await SignalingClient.connect(
        host: host,
        port: port,
        deviceId: pairings.deviceId,
        name: _deviceName(),
        auth: auth,
        expectedCameraId: expectedCameraId,
      );
      final now = DateTime.now();
      final camera = PairedCamera(
        id: client.cameraId,
        name: client.cameraName,
        secret: client.secret,
        host: host,
        port: port,
        pairedAt: pairings.byId(client.cameraId)?.pairedAt ?? now,
        lastConnectedAt: now,
      );
      unawaited(pairings.save(camera));
      _target = camera;

      final peer = await WebRtcPeer.monitor();
      if (!mounted) {
        await peer.close();
        await client.close();
        return;
      }
      _streams = peer.remoteStreams.listen((stream) {
        if (mounted) setState(() => _renderer.srcObject = stream);
      });
      final session = MonitorSession.start(
        client: client,
        peer: peer,
        soundConfig: _soundConfig,
      );
      _session = session;
      _states = session.states.listen(_onSessionState);
      _sounds = session.sounds.listen(_onSound);
      setState(() {
        _state = session.state;
        _connecting = false;
      });
    } on SignalingException catch (e) {
      final forgotten =
          e.code == SignalingErrorCode.notPaired && expectedCameraId != null;
      if (forgotten) {
        // The camera forgot this monitor: the saved secret is useless. Go
        // straight to the PIN, since pairing again is the only way back.
        await pairings.forget(expectedCameraId);
        unawaited(
          _pairAgain(
            cameraId: expectedCameraId,
            name: label,
            host: host,
            port: port,
          ),
        );
        return;
      }
      if (!retry) {
        _showError(pairingErrorText(e));
      } else if (shouldRetryAfter(e.code)) {
        _scheduleRetry();
      } else {
        _stopRetrying(pairingErrorText(e));
      }
    } on Object catch (e) {
      await client?.close();
      if (retry) {
        _scheduleRetry();
      } else {
        _showError('Não foi possível conectar à câmera.\n\n$e');
      }
    }
  }

  void _onSessionState(MonitorSessionState state) {
    if (!mounted) return;
    if (state is MonitorConnected) {
      _stopLostAlarm();
      _lost = null;
    }
    if (state is MonitorDisconnected && state.isLost) {
      _startLostAlarm();
      _lost = state;
    }
    setState(() => _state = state);
    switch (state) {
      case MonitorConnected():
        _backoff.reset();
      case MonitorDisconnected(:final reason)
          when shouldReconnectAfter(reason) && _target != null:
        _scheduleRetry();
      case MonitorConnecting() || MonitorDisconnected():
        break;
    }
  }

  void _onSound(SoundEvent event) {
    if (!mounted) return;
    setState(() => _lastSoundAt = DateTime.now());
    unawaited(_alerts.soundAlert());
  }

  /// Rings now and every [_lostAlarmRepeat] until connected again, the
  /// parent silences it or leaves. Several losses in a row ring only once.
  void _startLostAlarm() {
    if (_lostAlarm != null || _lostAlarmSilenced) return;
    unawaited(_alerts.connectionLost());
    _lostAlarm = Timer.periodic(
      _lostAlarmRepeat,
      (_) => unawaited(_alerts.connectionLost()),
    );
  }

  void _silenceLostAlarm() {
    _lostAlarm?.cancel();
    _lostAlarm = null;
    if (mounted) setState(() => _lostAlarmSilenced = true);
  }

  void _stopLostAlarm() {
    _lost = null;
    _lostAlarm?.cancel();
    _lostAlarm = null;
    _lostAlarmSilenced = false;
  }

  Future<void> _openSoundSettings() => showSoundSettingsSheet(
    context,
    initial: _soundConfig,
    levels: _session?.levels,
    onChanged: (config) {
      _soundConfig = config;
      _session?.soundConfig = config;
      unawaited(_soundSettings.save(config));
    },
  );

  void _scheduleRetry() {
    final target = _target;
    if (!mounted || target == null) return;
    _cancelRetry();
    final delay = _backoff.next();
    _retryTimer = Timer(delay, () => _connectTo(target, retry: true));
    // Redraw every second for the countdown.
    _countdown = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    setState(() {
      _connecting = false;
      _retryAt = DateTime.now().add(delay);
    });
  }

  void _stopRetrying(String reason) {
    _cancelRetry();
    if (!mounted) return;
    setState(() {
      _connecting = false;
      _retryStopped = reason;
    });
  }

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _countdown?.cancel();
    _countdown = null;
    _retryAt = null;
  }

  void _showError(String message) {
    _stopLostAlarm();
    unawaited(_background.stop());
    if (!mounted) return;
    setState(() {
      _connecting = false;
      _error = message;
      _state = null;
      _target = null;
    });
  }

  static String _deviceName() {
    try {
      final name = Platform.localHostname;
      if (name.isNotEmpty && name != 'localhost') return name;
    } on Object {
      // Fall through.
    }
    return 'Monitor';
  }

  Future<void> _hangUp() async {
    await _states?.cancel();
    _states = null;
    await _streams?.cancel();
    _streams = null;
    await _sounds?.cancel();
    _sounds = null;
    final session = _session;
    _session = null;
    if (_rendererReady) _renderer.srcObject = null;
    await session?.dispose();
  }

  Future<void> _disconnect() async {
    _cancelRetry();
    _stopLostAlarm();
    _lastSoundAt = null;
    _backoff.reset();
    _retryStopped = null;
    _target = null;
    await _hangUp();
    await _background.stop();
    if (mounted) setState(() => _state = null);
  }

  Future<void> _scanQr() async {
    final link = await Navigator.of(context).push<PairingLink>(
      MaterialPageRoute(builder: (_) => const QrScanScreen()),
    );
    if (link == null || !mounted) return;
    await _pairWith(
      host: link.host,
      port: link.port,
      pin: link.pin,
      cameraId: link.cameraId,
    );
  }

  Future<void> _typeAddress() async {
    final typed = await askAddressAndPin(context);
    if (typed == null || !mounted) return;
    await _pairWith(
      host: typed.address.host,
      port: typed.address.port,
      pin: typed.pin,
    );
  }

  Future<void> _pairFound(DiscoveredCamera camera) async {
    final pin = await askPin(context, cameraName: camera.name);
    if (pin == null || !mounted) return;
    await _pairWith(
      host: camera.host,
      port: camera.port,
      pin: pin,
      cameraId: camera.id,
      label: camera.name,
    );
  }

  /// After the camera forgot this monitor: back to the list, explain why,
  /// and ask for the PIN right away.
  Future<void> _pairAgain({
    required String cameraId,
    required String name,
    required String host,
    required int port,
  }) async {
    _cancelRetry();
    _stopLostAlarm();
    _backoff.reset();
    unawaited(_background.stop());
    if (!mounted) return;
    setState(() {
      _connecting = false;
      _state = null;
      _target = null;
      _retryStopped = null;
      _error =
          'A câmera $name esqueceu este monitor. Digite o PIN que aparece '
          'nela para parear de novo.';
    });
    final pin = await askPin(context, cameraName: name);
    if (pin == null || !mounted) return;
    final found = _foundById(cameraId);
    await _pairWith(
      host: found?.host ?? host,
      port: found?.port ?? port,
      pin: pin,
      cameraId: cameraId,
      label: name,
    );
  }

  Future<void> _forget(PairedCamera camera) async {
    final confirmed = await confirmForget(
      context,
      name: camera.name,
      otherSide: 'câmera',
    );
    if (!confirmed || !mounted) return;
    await _pairings?.forget(camera.id);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _cancelRetry();
    _stopLostAlarm();
    unawaited(_alerts.dispose());
    unawaited(_foundSub?.cancel());
    unawaited(_discovery.stop());
    unawaited(
      _hangUp().whenComplete(() {
        if (_rendererReady) _renderer.dispose();
        return _background.stop();
      }),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return Scaffold(
      appBar: AppBar(
        title: Text(state == null ? 'Monitor' : (_target?.name ?? 'Monitor')),
        actions: [
          if (_lostAlarm != null)
            IconButton(
              key: const Key('monitor-silence-alarm'),
              tooltip: 'Silenciar alarme',
              icon: const Icon(Icons.notifications_off_outlined),
              onPressed: _silenceLostAlarm,
            ),
          if (state != null)
            IconButton(
              key: const Key('monitor-sound-settings'),
              tooltip: 'Alerta de barulho',
              icon: const Icon(Icons.tune),
              onPressed: _openSoundSettings,
            ),
          if (state is MonitorConnecting || state is MonitorConnected)
            IconButton(
              tooltip: 'Desconectar',
              icon: const Icon(Icons.close),
              onPressed: _disconnect,
            ),
        ],
      ),
      body: state == null ? _picker(context) : _viewer(context, state),
    );
  }

  Widget _picker(BuildContext context) {
    final pairings = _pairings;
    if (pairings == null) {
      final loadError = _loadError;
      return Center(
        child: loadError == null
            ? const CircularProgressIndicator()
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Text(loadError, textAlign: TextAlign.center),
              ),
      );
    }
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final paired = pairings.cameras;
    final pairedIds = {for (final c in paired) c.id};
    final unpaired = [
      for (final c in _found)
        if (!pairedIds.contains(c.id)) c,
    ];
    final error = _error;

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          if (_connecting)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  Text(
                    'Conectando a ${_connectingTo ?? 'câmera'}…',
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Text(
                error,
                key: const Key('monitor-error'),
                style: textTheme.bodyLarge?.copyWith(color: colors.error),
              ),
            ),
          if (paired.isNotEmpty) ...[
            _SectionTitle('Minhas câmeras'),
            for (final camera in paired)
              ListTile(
                key: Key('paired-${camera.id}'),
                leading: Icon(
                  Icons.videocam,
                  color: _foundById(camera.id) != null ? colors.primary : null,
                ),
                title: Text(camera.name),
                subtitle: Text(
                  _foundById(camera.id) != null
                      ? 'Na rede. Toque para conectar.'
                      : 'Não encontrada na rede agora. Toque para tentar.',
                ),
                enabled: !_connecting,
                onTap: () => _connectTo(camera),
                trailing: IconButton(
                  key: Key('forget-camera-${camera.id}'),
                  tooltip: 'Esquecer',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _connecting ? null : () => _forget(camera),
                ),
              ),
            const SizedBox(height: 16),
          ],
          _SectionTitle(
            paired.isEmpty ? 'Parear com a câmera' : 'Parear outra câmera',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'No outro aparelho, abra o LullCam e toque em Câmera. '
              'Só é preciso parear uma vez.',
              style: textTheme.bodyMedium,
            ),
          ),
          const SizedBox(height: 8),
          for (final camera in unpaired)
            ListTile(
              key: Key('found-${camera.id}'),
              leading: const Icon(Icons.videocam_outlined),
              title: Text(camera.name),
              subtitle: const Text('Encontrada na rede. Toque e digite o PIN.'),
              enabled: !_connecting,
              onTap: () => _pairFound(camera),
            ),
          if (unpaired.isEmpty)
            const ListTile(
              leading: SizedBox.square(
                dimension: 24,
                child: Padding(
                  padding: EdgeInsets.all(2),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              title: Text('Procurando câmeras na rede…'),
              subtitle: Text('Se não aparecer, use o QR code.'),
            ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  key: const Key('monitor-scan-qr'),
                  onPressed: _connecting ? null : _scanQr,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Ler QR code da câmera'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const Key('monitor-type-address'),
                  onPressed: _connecting ? null : _typeAddress,
                  icon: const Icon(Icons.keyboard_outlined),
                  label: const Text('Digitar endereço e PIN'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _viewer(BuildContext context, MonitorSessionState state) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RTCVideoView(
          _renderer,
          objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
        ),
        if (state is MonitorConnecting && _lost == null)
          const Center(child: CircularProgressIndicator()),
        if (_lastSoundAt case final at? when state is MonitorConnected)
          Positioned(
            left: 16,
            right: 16,
            top: 16,
            child: _SoundBanner(
              at: at,
              onDismiss: () => setState(() => _lastSoundAt = null),
            ),
          ),
        if (state is MonitorDisconnected ||
            (state is MonitorConnecting && _lost != null))
          _DisconnectedBanner(
            state: state is MonitorDisconnected ? state : _lost!,
            detail: state is MonitorConnecting
                ? 'Reconectando…'
                : _retryDetail(),
            onSilence: _lostAlarm == null ? null : _silenceLostAlarm,
            onReconnect:
                _connecting || _target == null || state is MonitorConnecting
                ? null
                : () => _connectTo(_target!, retry: true),
            onBack: _disconnect,
          ),
      ],
    );
  }
}

extension on _MonitorScreenState {
  /// Line under "Conexão perdida" saying what the monitor is doing about it.
  String? _retryDetail() {
    if (_connecting) return 'Reconectando…';
    final stopped = _retryStopped;
    if (stopped != null) return stopped;
    final at = _retryAt;
    if (at == null) return null;
    final seconds = (at.difference(DateTime.now()).inMilliseconds / 1000)
        .ceil()
        .clamp(0, 999);
    return 'Tentando reconectar em $seconds s '
        '(tentativa ${_backoff.attempt})';
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}

class _SoundBanner extends StatelessWidget {
  const _SoundBanner({required this.at, required this.onDismiss});

  final DateTime at;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final time = TimeOfDay.fromDateTime(at).format(context);
    return Card(
      key: const Key('monitor-sound-banner'),
      color: colors.tertiaryContainer,
      child: ListTile(
        leading: Icon(Icons.graphic_eq, color: colors.onTertiaryContainer),
        title: Text(
          'Barulho no quarto',
          style: TextStyle(color: colors.onTertiaryContainer),
        ),
        subtitle: Text(
          'Às $time',
          style: TextStyle(color: colors.onTertiaryContainer),
        ),
        trailing: IconButton(
          tooltip: 'Dispensar',
          icon: Icon(Icons.close, color: colors.onTertiaryContainer),
          onPressed: onDismiss,
        ),
      ),
    );
  }
}

class _DisconnectedBanner extends StatelessWidget {
  const _DisconnectedBanner({
    required this.state,
    required this.detail,
    required this.onSilence,
    required this.onReconnect,
    required this.onBack,
  });

  final MonitorDisconnected state;
  final String? detail;

  /// Null when the alarm is not ringing.
  final VoidCallback? onSilence;
  final VoidCallback? onReconnect;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return ColoredBox(
      color: state.isLost ? colors.errorContainer : colors.surface,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.wifi_off,
                size: 64,
                color: state.isLost ? colors.onErrorContainer : null,
              ),
              const SizedBox(height: 16),
              Text(
                disconnectText(state.reason),
                textAlign: TextAlign.center,
                style: textTheme.headlineMedium?.copyWith(
                  color: state.isLost ? colors.onErrorContainer : null,
                ),
              ),
              if (detail != null) ...[
                const SizedBox(height: 12),
                Text(
                  detail!,
                  key: const Key('monitor-retry-detail'),
                  textAlign: TextAlign.center,
                  style: textTheme.titleMedium?.copyWith(
                    color: state.isLost ? colors.onErrorContainer : null,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: onReconnect,
                child: Text(state.isLost ? 'Reconectar agora' : 'Reconectar'),
              ),
              if (onSilence != null)
                OutlinedButton.icon(
                  key: const Key('monitor-silence-alarm-banner'),
                  onPressed: onSilence,
                  icon: const Icon(Icons.notifications_off_outlined),
                  label: const Text('Silenciar alarme'),
                ),
              TextButton(onPressed: onBack, child: const Text('Voltar')),
            ],
          ),
        ),
      ),
    );
  }
}

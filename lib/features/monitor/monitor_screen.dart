import 'dart:async';
import 'dart:io';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/signaling/signaling.dart';
import '../../core/webrtc/monitor_session.dart';
import '../../core/webrtc/webrtc_peer.dart';
import '../pairing/camera_address.dart';
import 'monitor_messages.dart';

/// Monitor mode: the parent types the camera's address and PIN, then watches
/// and listens.
///
/// Typing the address is temporary: mDNS discovery and the QR code replace it
/// in the next steps.
class MonitorScreen extends StatefulWidget {
  const MonitorScreen({super.key});

  @override
  State<MonitorScreen> createState() => _MonitorScreenState();
}

class _MonitorScreenState extends State<MonitorScreen> {
  // Kept across visits to this screen, so reconnecting needs no typing.
  static String _lastAddress = '';
  static String _lastPin = '';

  final _formKey = GlobalKey<FormState>();
  late final _addressController = TextEditingController(text: _lastAddress);
  late final _pinController = TextEditingController(text: _lastPin);
  final _renderer = RTCVideoRenderer();
  bool _rendererReady = false;

  bool _connecting = false;
  String? _error;
  MonitorSession? _session;
  StreamSubscription<MonitorSessionState>? _states;
  StreamSubscription<MediaStream>? _streams;
  MonitorSessionState? _state;
  String? _cameraName;

  Future<void> _connect() async {
    // The form is not on screen when reconnecting from the video view; the
    // controllers still hold what was typed.
    final form = _formKey.currentState;
    if (form != null && !form.validate()) return;
    final address = parseCameraAddress(_addressController.text);
    if (address == null) return;
    final pin = _pinController.text.trim();
    _lastAddress = _addressController.text.trim();
    _lastPin = pin;

    setState(() {
      _connecting = true;
      _error = null;
    });
    await _hangUp();

    SignalingClient? client;
    try {
      if (!_rendererReady) {
        await _renderer.initialize();
        _rendererReady = true;
      }
      client = await SignalingClient.connect(
        host: address.host,
        port: address.port,
        pin: pin,
        name: _deviceName(),
      );
      final peer = await WebRtcPeer.monitor();
      if (!mounted) {
        await peer.close();
        await client.close();
        return;
      }
      _streams = peer.remoteStreams.listen((stream) {
        if (mounted) setState(() => _renderer.srcObject = stream);
      });
      final session = MonitorSession.start(client: client, peer: peer);
      _session = session;
      _cameraName = client.cameraName;
      _states = session.states.listen((s) {
        if (mounted) setState(() => _state = s);
      });
      setState(() {
        _state = session.state;
        _connecting = false;
      });
    } on SignalingException catch (e) {
      _showError(pairingErrorText(e));
    } on Object catch (e) {
      await client?.close();
      _showError('Não foi possível conectar à câmera.\n\n$e');
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() {
      _connecting = false;
      _error = message;
      _state = null;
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
    final session = _session;
    _session = null;
    if (_rendererReady) _renderer.srcObject = null;
    await session?.dispose();
  }

  Future<void> _disconnect() async {
    await _hangUp();
    if (mounted) setState(() => _state = null);
  }

  @override
  void dispose() {
    _addressController.dispose();
    _pinController.dispose();
    unawaited(
      _hangUp().whenComplete(() {
        if (_rendererReady) _renderer.dispose();
      }),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return Scaffold(
      appBar: AppBar(
        title: Text(state == null ? 'Monitor' : (_cameraName ?? 'Monitor')),
        actions: [
          if (state is MonitorConnecting || state is MonitorConnected)
            IconButton(
              tooltip: 'Desconectar',
              icon: const Icon(Icons.close),
              onPressed: _disconnect,
            ),
        ],
      ),
      body: state == null ? _form(context) : _viewer(context, state),
    );
  }

  Widget _form(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final error = _error;
    return SafeArea(
      child: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'Digite o endereço e o PIN que aparecem na tela da câmera.',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 24),
            TextFormField(
              key: const Key('monitor-address'),
              controller: _addressController,
              decoration: const InputDecoration(
                labelText: 'Endereço',
                hintText: '192.168.0.10:54321',
                border: OutlineInputBorder(),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              autocorrect: false,
              validator: (value) => parseCameraAddress(value ?? '') == null
                  ? 'Use o formato 192.168.0.10:54321'
                  : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const Key('monitor-pin'),
              controller: _pinController,
              decoration: const InputDecoration(
                labelText: 'PIN',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.number,
              maxLength: pinLength,
              validator: (value) => isValidPinFormat(value?.trim() ?? '')
                  ? null
                  : 'O PIN tem $pinLength dígitos',
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('monitor-connect'),
              onPressed: _connecting ? null : _connect,
              child: _connecting
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Conectar'),
            ),
            if (error != null) ...[
              const SizedBox(height: 16),
              Text(
                error,
                style: textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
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
        if (state is MonitorConnecting)
          const Center(child: CircularProgressIndicator()),
        if (state is MonitorDisconnected)
          _DisconnectedBanner(
            state: state,
            onReconnect: _connecting ? null : _connect,
            onBack: _disconnect,
          ),
      ],
    );
  }
}

class _DisconnectedBanner extends StatelessWidget {
  const _DisconnectedBanner({
    required this.state,
    required this.onReconnect,
    required this.onBack,
  });

  final MonitorDisconnected state;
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
              const SizedBox(height: 24),
              FilledButton(
                onPressed: onReconnect,
                child: const Text('Reconectar'),
              ),
              TextButton(onPressed: onBack, child: const Text('Voltar')),
            ],
          ),
        ),
      ),
    );
  }
}

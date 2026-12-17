import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/network/local_address.dart';
import '../../core/signaling/signaling.dart';
import '../../core/webrtc/camera_session.dart';
import '../../core/webrtc/media_config.dart';
import '../../core/webrtc/webrtc_peer.dart';

/// Camera mode: shows the local preview, the address and the PIN, and streams
/// to the monitor once it pairs.
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  /// Name the monitor shows for this camera.
  static const String cameraName = 'Quarto do bebê';

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  final _renderer = RTCVideoRenderer();
  MediaStream? _stream;
  SignalingServer? _server;
  CameraSession? _session;
  StreamSubscription<CameraSessionState>? _states;

  String _facingMode = 'environment';
  String? _address;
  String? _error;
  bool _starting = true;
  CameraSessionState _state = const CameraWaiting();

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      await _renderer.initialize();
      // Asks for camera and microphone permission the first time.
      final stream = await navigator.mediaDevices.getUserMedia(
        MediaConfig.cameraConstraints(facingMode: _facingMode),
      );
      if (!mounted) {
        await _disposeStream(stream);
        return;
      }
      _stream = stream;
      _renderer.srcObject = stream;
    } on Object catch (e) {
      _fail(
        'Não foi possível abrir a câmera e o microfone. '
        'Confira se o LullCam tem permissão nos Ajustes do aparelho.\n\n$e',
      );
      return;
    }

    try {
      final server = SignalingServer(
        pin: generatePin(),
        cameraName: CameraScreen.cameraName,
      );
      final session = CameraSession(
        server: server,
        createPeer: () => WebRtcPeer.camera(_stream!),
      );
      _states = session.states.listen((s) {
        if (mounted) setState(() => _state = s);
      });
      _server = server;
      _session = session;
      await server.start();
      _address = await findLocalAddress();
    } on Object catch (e) {
      _fail('Não foi possível iniciar a conexão local.\n\n$e');
      return;
    }

    unawaited(WakelockPlus.enable().catchError((Object _) {}));
    if (mounted) setState(() => _starting = false);
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _starting = false;
    });
  }

  Future<void> _switchCamera() async {
    final track = _stream?.getVideoTracks().firstOrNull;
    if (track == null) return;
    await Helper.switchCamera(track);
    setState(() {
      _facingMode = _facingMode == 'user' ? 'environment' : 'user';
    });
  }

  static Future<void> _disposeStream(MediaStream stream) async {
    for (final track in stream.getTracks()) {
      await track.stop();
    }
    await stream.dispose();
  }

  @override
  void dispose() {
    unawaited(_teardown());
    super.dispose();
  }

  Future<void> _teardown() async {
    await _states?.cancel();
    await _session?.dispose();
    await _server?.dispose();
    try {
      final stream = _stream;
      _renderer.srcObject = null;
      if (stream != null) await _disposeStream(stream);
      await _renderer.dispose();
    } on Object {
      // Nothing left to do if the platform side is already gone.
    }
    await WakelockPlus.disable().catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Câmera'),
        actions: [
          if (_stream != null)
            IconButton(
              tooltip: 'Trocar câmera',
              icon: const Icon(Icons.cameraswitch_outlined),
              onPressed: _switchCamera,
            ),
        ],
      ),
      body: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(error, textAlign: TextAlign.center),
        ),
      );
    }
    if (_starting) {
      return const Center(child: CircularProgressIndicator());
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        RTCVideoView(
          _renderer,
          mirror: _facingMode == 'user',
          objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: SafeArea(
            child: _InfoCard(state: _state, info: _pairingInfo),
          ),
        ),
      ],
    );
  }

  _PairingInfo? get _pairingInfo {
    final server = _server;
    if (server == null) return null;
    return (address: _address, port: server.port, pin: server.pin);
  }
}

typedef _PairingInfo = ({String? address, int port, String pin});

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.state, required this.info});

  final CameraSessionState state;
  final _PairingInfo? info;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final info = this.info;
    final children = switch (state) {
      CameraWaiting() => [
        Text('Aguardando o monitor', style: textTheme.titleMedium),
        if (info != null) ...[
          const SizedBox(height: 12),
          Text('PIN', style: textTheme.labelMedium),
          SelectableText(
            info.pin,
            key: const Key('camera-pin'),
            style: textTheme.displaySmall?.copyWith(letterSpacing: 6),
          ),
          const SizedBox(height: 8),
          Text('Endereço', style: textTheme.labelMedium),
          SelectableText(
            info.address == null
                ? 'Sem Wi-Fi (porta ${info.port})'
                : '${info.address}:${info.port}',
            key: const Key('camera-address'),
            style: textTheme.titleLarge,
          ),
        ],
      ],
      CameraConnecting(:final monitorName) => [
        Text('Conectando a $monitorName…', style: textTheme.titleMedium),
      ],
      CameraStreaming(:final monitorName) => [
        Text('Transmitindo para $monitorName', style: textTheme.titleMedium),
      ],
    };
    return Card(
      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.85),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

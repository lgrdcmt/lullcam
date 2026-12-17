import 'dart:async';

import 'dart:io';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../app/services.dart';
import '../../core/network/local_address.dart';
import '../../core/pairing/camera_pairings.dart';
import '../../core/pairing/pairing_link.dart';
import '../../core/signaling/signaling.dart';
import '../../core/webrtc/camera_session.dart';
import '../../core/webrtc/media_config.dart';
import '../../core/webrtc/webrtc_peer.dart';
import '../pairing/camera_discovery.dart';
import 'paired_monitors_sheet.dart';

/// Camera mode: shows the local preview and, for new monitors, a QR code and
/// a PIN. Streams to the monitor once it connects. Paired monitors come back
/// on their own.
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, required this.services});

  final AppServices services;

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
  CameraPairings? _pairings;
  late final CameraAdvertiser _advertiser = widget.services.createAdvertiser();
  StreamSubscription<CameraSessionState>? _states;
  StreamSubscription<SignalingServerEvent>? _serverEvents;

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
      final pairings = await CameraPairings.load(widget.services.store);
      final server = SignalingServer(
        pin: generatePin(),
        cameraName: CameraScreen.cameraName,
        cameraId: pairings.cameraId,
        pairedMonitors: pairings,
      );
      final session = CameraSession(
        server: server,
        createPeer: () => WebRtcPeer.camera(_stream!),
      );
      _states = session.states.listen((s) {
        if (mounted) setState(() => _state = s);
      });
      _serverEvents = server.events.listen((event) {
        // Refresh the count of paired monitors.
        if (event is PeerConnected && event.newlyPaired && mounted) {
          setState(() {});
        }
      });
      _pairings = pairings;
      _server = server;
      _session = session;
      await _startServer(server, pairings.lastPort);
      pairings.lastPort = server.port;
      _address = await findLocalAddress();
      unawaited(
        _advertiser.start(
          name: CameraScreen.cameraName,
          port: server.port,
          cameraId: pairings.cameraId,
          address: _address,
        ),
      );
    } on Object catch (e) {
      _fail('Não foi possível iniciar a conexão local.\n\n$e');
      return;
    }

    unawaited(WakelockPlus.enable().catchError((Object _) {}));
    if (mounted) setState(() => _starting = false);
  }

  /// Tries the port used last time first, so paired monitors find the
  /// camera at the same address even without mDNS.
  static Future<void> _startServer(SignalingServer server, int? port) async {
    if (port != null) {
      try {
        await server.start(port: port);
        return;
      } on SocketException {
        // Taken by another app: let the system pick one.
      }
    }
    await server.start();
  }

  Future<void> _showPairedMonitors() async {
    final pairings = _pairings;
    if (pairings == null) return;
    await showPairedMonitorsSheet(
      context,
      pairings: pairings,
      onForget: (monitor) => _server?.disconnectMonitor(monitor.id),
    );
    if (mounted) setState(() {});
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
    await _advertiser.stop();
    await _serverEvents?.cancel();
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
          if (_pairings != null)
            IconButton(
              key: const Key('camera-paired-monitors'),
              tooltip: 'Monitores pareados',
              icon: const Icon(Icons.devices_outlined),
              onPressed: _showPairedMonitors,
            ),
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
    if (server == null || !server.isRunning) return null;
    return (
      address: _address,
      port: server.port,
      pin: server.pin,
      cameraId: server.cameraId,
      pairedCount: _pairings?.monitors.length ?? 0,
    );
  }
}

typedef _PairingInfo = ({
  String? address,
  int port,
  String pin,
  String cameraId,
  int pairedCount,
});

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
          if (info.pairedCount > 0)
            Text(
              info.pairedCount == 1
                  ? 'O monitor pareado reconecta sozinho.'
                  : 'Os ${info.pairedCount} monitores pareados reconectam '
                        'sozinhos.',
              style: textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          const SizedBox(height: 12),
          Text(
            'Para parear um monitor novo, leia o QR code ou escolha esta '
            'câmera na lista e digite o PIN.',
            style: textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 24,
            runSpacing: 12,
            children: [
              if (info.address case final address?)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: QrImageView(
                      key: const Key('camera-qr'),
                      data: PairingLink(
                        host: address,
                        port: info.port,
                        pin: info.pin,
                        cameraId: info.cameraId,
                      ).toString(),
                      size: 140,
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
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
                    style: textTheme.titleMedium,
                  ),
                ],
              ),
            ],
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

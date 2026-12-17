import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/signaling/signaling.dart';
import 'package:lullcam/core/webrtc/camera_session.dart';
import 'package:lullcam/core/webrtc/monitor_session.dart';
import 'package:lullcam/core/webrtc/rtc_peer.dart';

const _pin = '042137';

/// Records what the session asks of it. Emits a local candidate in the middle
/// of creating each description, like real WebRTC can, to check that the
/// candidate is held back until the description was sent.
class FakePeer implements RtcPeer {
  FakePeer(this.label);

  final String label;
  final log = <String>[];
  final _candidates = StreamController<IceCandidateMessage>.broadcast(
    sync: true,
  );
  final _states = StreamController<RtcPeerState>.broadcast();
  bool closed = false;

  void emitState(RtcPeerState state) => _states.add(state);

  @override
  Stream<IceCandidateMessage> get localCandidates => _candidates.stream;

  @override
  Stream<RtcPeerState> get states => _states.stream;

  @override
  Future<String> createOffer() async {
    log.add('createOffer');
    _candidates.add(IceCandidateMessage(candidate: '$label-candidate'));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return '$label-offer';
  }

  @override
  Future<String> createAnswer(String offerSdp) async {
    log.add('createAnswer($offerSdp)');
    _candidates.add(IceCandidateMessage(candidate: '$label-candidate'));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return '$label-answer';
  }

  @override
  Future<void> setAnswer(String answerSdp) async {
    // Slow on purpose: a candidate arriving meanwhile must wait.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    log.add('setAnswer($answerSdp)');
  }

  @override
  Future<void> addCandidate(IceCandidateMessage candidate) async {
    log.add('addCandidate(${candidate.candidate})');
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

Future<void> waitFor(bool Function() condition, [String? what]) async {
  for (var i = 0; i < 300; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Timed out waiting for ${what ?? 'condition'}');
}

void main() {
  late SignalingServer server;
  late CameraSession camera;
  late List<FakePeer> cameraPeers;
  final monitors = <MonitorSession>[];

  setUp(() async {
    server = SignalingServer(pin: _pin, cameraName: 'Quarto do bebê');
    cameraPeers = [];
    camera = CameraSession(
      server: server,
      createPeer: () async {
        final peer = FakePeer('camera');
        cameraPeers.add(peer);
        return peer;
      },
    );
    await server.start(address: InternetAddress.loopbackIPv4);
  });

  tearDown(() async {
    for (final m in monitors) {
      await m.dispose();
    }
    monitors.clear();
    await camera.dispose();
    await server.dispose();
  });

  Future<(MonitorSession, FakePeer)> connectMonitor([
    String name = 'iPhone',
  ]) async {
    final client = await SignalingClient.connect(
      host: '127.0.0.1',
      port: server.port,
      deviceId: 'device-$name',
      auth: const PinAuth(_pin),
      name: name,
      timeout: const Duration(seconds: 2),
    );
    final peer = FakePeer('monitor');
    final session = MonitorSession.start(client: client, peer: peer);
    monitors.add(session);
    return (session, peer);
  }

  test('camera offers, monitor answers, candidates follow', () async {
    final (monitor, monitorPeer) = await connectMonitor();

    await waitFor(() => cameraPeers.length == 1, 'camera peer');
    final cameraPeer = cameraPeers.single;
    await waitFor(
      () => cameraPeer.log.length == 3,
      'camera log, got ${cameraPeer.log}',
    );
    await waitFor(() => monitorPeer.log.length == 2, 'monitor log');

    expect(monitorPeer.log, [
      'createAnswer(camera-offer)',
      'addCandidate(camera-candidate)',
    ]);
    expect(cameraPeer.log, [
      'createOffer',
      'setAnswer(monitor-answer)',
      'addCandidate(monitor-candidate)',
    ]);
    expect(camera.state, isA<CameraConnecting>());
    expect(monitor.state, isA<MonitorConnecting>());
  });

  test('both sides report media flowing', () async {
    final (monitor, monitorPeer) = await connectMonitor();
    await waitFor(() => cameraPeers.length == 1);

    cameraPeers.single.emitState(RtcPeerState.connected);
    monitorPeer.emitState(RtcPeerState.connected);

    await waitFor(() => camera.state is CameraStreaming, 'camera streaming');
    await waitFor(() => monitor.state is MonitorConnected, 'monitor connected');
    expect((camera.state as CameraStreaming).monitorName, 'iPhone');
  });

  test('monitor hanging up closes the camera peer', () async {
    final (monitor, monitorPeer) = await connectMonitor();
    await waitFor(() => cameraPeers.length == 1);

    await monitor.close();

    expect(monitorPeer.closed, isTrue);
    expect(
      (monitor.state as MonitorDisconnected).isLost,
      isFalse,
      reason: 'hanging up on purpose is not a lost connection',
    );
    await waitFor(() => cameraPeers.single.closed, 'camera peer closed');
    await waitFor(() => camera.state is CameraWaiting, 'camera waiting');
  });

  test('camera stopping tells the monitor it ended on purpose', () async {
    final (monitor, monitorPeer) = await connectMonitor();
    await waitFor(() => cameraPeers.length == 1);

    await server.stop();

    await waitFor(() => monitor.state is MonitorDisconnected);
    final state = monitor.state as MonitorDisconnected;
    expect(state.reason, SignalingDisconnectReason.bye);
    expect(monitorPeer.closed, isTrue);
  });

  test('a failed WebRTC connection is reported as lost', () async {
    final (monitor, monitorPeer) = await connectMonitor();
    await waitFor(() => cameraPeers.length == 1);

    monitorPeer.emitState(RtcPeerState.failed);

    await waitFor(() => monitor.state is MonitorDisconnected);
    expect((monitor.state as MonitorDisconnected).isLost, isTrue);
    await waitFor(() => camera.state is CameraWaiting, 'camera waiting');
  });

  test('a new monitor replaces the old one with a fresh peer', () async {
    final (first, _) = await connectMonitor('iPhone');
    await waitFor(() => cameraPeers.length == 1);

    final (second, secondPeer) = await connectMonitor('iPad');
    await waitFor(() => cameraPeers.length == 2, 'second camera peer');

    expect(cameraPeers.first.closed, isTrue);
    await waitFor(() => first.state is MonitorDisconnected);
    expect(
      (first.state as MonitorDisconnected).reason,
      SignalingDisconnectReason.replaced,
    );
    await waitFor(
      () => secondPeer.log.contains('createAnswer(camera-offer)'),
      'second monitor answered',
    );
    expect(second.state, isA<MonitorConnecting>());
  });
}

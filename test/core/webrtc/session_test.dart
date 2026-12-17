import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/audio/audio_level.dart';
import 'package:lullcam/core/audio/sound_detection_config.dart';
import 'package:lullcam/core/audio/sound_event.dart';
import 'package:lullcam/core/signaling/signaling.dart';
import 'package:lullcam/core/webrtc/camera_session.dart';
import 'package:lullcam/core/webrtc/channel_message.dart';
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
  final _channelMessages = StreamController<String>.broadcast();
  final _channelOpened = StreamController<void>.broadcast();
  bool closed = false;

  /// The other end of the data channel, set by [link].
  FakePeer? remote;

  /// Messages sent on the data channel, decoded.
  final sent = <ChannelMessage>[];

  /// What [microphoneStats] returns next.
  AudioSourceStats? micStats;

  /// When false, messages from the other side are dropped (Wi-Fi gone).
  bool reachable = true;

  @override
  bool isChannelOpen = false;

  void emitState(RtcPeerState state) => _states.add(state);

  /// Opens a data channel between two peers.
  static void link(FakePeer a, FakePeer b) {
    a.remote = b;
    b.remote = a;
    for (final p in [a, b]) {
      p.isChannelOpen = true;
      p._channelOpened.add(null);
    }
  }

  @override
  Stream<String> get channelMessages => _channelMessages.stream;

  @override
  Stream<void> get channelOpened => _channelOpened.stream;

  @override
  void sendOnChannel(String text) {
    if (!isChannelOpen || closed) return;
    sent.add(ChannelMessage.decode(text)!);
    final remote = this.remote;
    if (remote != null && remote.reachable && !remote.closed) {
      remote._channelMessages.add(text);
    }
  }

  @override
  Future<AudioSourceStats?> microphoneStats() async => micStats;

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
    isChannelOpen = false;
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
      soundSampleInterval: const Duration(milliseconds: 10),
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
    SoundDetectionConfig? soundConfig,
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
    final session = MonitorSession.start(
      client: client,
      peer: peer,
      soundConfig: soundConfig,
      heartbeatInterval: const Duration(milliseconds: 20),
      heartbeatTimeout: const Duration(milliseconds: 120),
      connectTimeout: const Duration(milliseconds: 300),
    );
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

  test('a data channel that never opens counts as lost', () async {
    final (monitor, monitorPeer) = await connectMonitor();
    await waitFor(() => cameraPeers.length == 1);
    // WebRTC says connected, but the channel never opens (stuck ICE).
    monitorPeer.emitState(RtcPeerState.connected);
    await waitFor(() => monitor.state is MonitorConnected);

    await waitFor(() => monitor.state is MonitorDisconnected, 'timeout');
    expect(
      (monitor.state as MonitorDisconnected).reason,
      SignalingDisconnectReason.connectionLost,
    );
  });

  group('data channel', () {
    Future<(MonitorSession, FakePeer, FakePeer)> connected([
      SoundDetectionConfig? soundConfig,
    ]) async {
      final (monitor, monitorPeer) = await connectMonitor(
        'iPhone',
        soundConfig,
      );
      await waitFor(() => cameraPeers.length == 1);
      final cameraPeer = cameraPeers.single;
      cameraPeer.emitState(RtcPeerState.connected);
      monitorPeer.emitState(RtcPeerState.connected);
      FakePeer.link(cameraPeer, monitorPeer);
      return (monitor, monitorPeer, cameraPeer);
    }

    test('monitor pings, camera answers, connection stays up', () async {
      final (monitor, monitorPeer, cameraPeer) = await connected();

      // Several timeouts' worth of time.
      await Future<void>.delayed(const Duration(milliseconds: 400));

      expect(monitor.state, isA<MonitorConnected>());
      final pings = monitorPeer.sent.whereType<PingMessage>().toList();
      final pongs = cameraPeer.sent.whereType<PongMessage>().toList();
      expect(pings.length, greaterThan(5));
      expect(
        pongs.map((p) => p.seq),
        pings.map((p) => p.seq).take(pongs.length),
      );
    });

    test('no pong for the timeout means connection lost', () async {
      final (monitor, monitorPeer, cameraPeer) = await connected();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(monitor.state, isA<MonitorConnected>());

      // The camera vanishes without a word: no bye, no WebRTC failure.
      monitorPeer.reachable = false;

      await waitFor(() => monitor.state is MonitorDisconnected, 'lost');
      final state = monitor.state as MonitorDisconnected;
      expect(state.reason, SignalingDisconnectReason.connectionLost);
      expect(state.isLost, isTrue);
      expect(monitorPeer.closed, isTrue);
      final pingsAtLoss = monitorPeer.sent.whereType<PingMessage>().length;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(
        monitorPeer.sent.whereType<PingMessage>().length,
        pingsAtLoss,
        reason: 'pings stop once the connection is lost',
      );
    });

    test('monitor sends its sound settings when the channel opens', () async {
      final config = SoundDetectionConfig(
        threshold: 0.3,
        minDuration: const Duration(milliseconds: 500),
      );
      final (monitor, _, cameraPeer) = await connected(config);
      await waitFor(
        () => cameraPeer.remote!.sent.contains(SoundConfigMessage(config)),
        'config sent',
      );

      final changed = config.copyWith(threshold: 0.05);
      monitor.soundConfig = changed;
      expect(cameraPeer.remote!.sent.last, SoundConfigMessage(changed));
    });

    test('connect timeout does not fire once the channel is open', () async {
      final (monitor, _, _) = await connected();
      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(monitor.state, isA<MonitorConnected>());
    });

    test('camera streams the microphone level to the monitor', () async {
      final (monitor, _, cameraPeer) = await connected();
      final levels = <double>[];
      monitor.levels.listen(levels.add);
      cameraPeer.micStats = (
        audioLevel: 0.3,
        totalAudioEnergy: null,
        totalSamplesDuration: null,
      );
      await waitFor(() => levels.length >= 3, 'levels');
      expect(levels.last, closeTo(0.3, 1e-9));
    });

    test('alerts again after a quiet break once the cooldown passed', () async {
      final config = SoundDetectionConfig(
        threshold: 0.2,
        minDuration: const Duration(milliseconds: 40),
        cooldown: const Duration(milliseconds: 150),
      );
      final (monitor, _, cameraPeer) = await connected(config);
      final sounds = <SoundEvent>[];
      monitor.sounds.listen(sounds.add);
      void mic(double level) => cameraPeer.micStats = (
        audioLevel: level,
        totalAudioEnergy: null,
        totalSamplesDuration: null,
      );

      mic(0.6);
      await waitFor(() => sounds.length == 1, 'first sound');
      mic(0.01);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      mic(0.5);
      await waitFor(() => sounds.length == 2, 'second sound');
    });

    test('loud microphone on the camera alerts the monitor', () async {
      final config = SoundDetectionConfig(
        threshold: 0.2,
        minDuration: const Duration(milliseconds: 50),
        cooldown: const Duration(seconds: 10),
      );
      final (monitor, _, cameraPeer) = await connected(config);
      final sounds = <SoundEvent>[];
      monitor.sounds.listen(sounds.add);

      cameraPeer.micStats = (
        audioLevel: 0.01,
        totalAudioEnergy: null,
        totalSamplesDuration: null,
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(sounds, isEmpty, reason: 'quiet room');

      cameraPeer.micStats = (
        audioLevel: 0.6,
        totalAudioEnergy: null,
        totalSamplesDuration: null,
      );
      await waitFor(() => sounds.isNotEmpty, 'sound event');
      expect(sounds.single.level, closeTo(0.6, 1e-9));

      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(sounds, hasLength(1), reason: 'cooldown holds the next one');
    });
  });
}

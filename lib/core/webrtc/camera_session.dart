import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;

import '../audio/sound_detector.dart';
import '../audio/sound_sampler.dart';
import '../signaling/signaling_message.dart';
import '../signaling/signaling_server.dart';
import 'channel_message.dart';
import 'negotiation.dart';
import 'rtc_peer.dart';

/// What the camera screen shows about the monitor.
sealed class CameraSessionState {
  const CameraSessionState();
}

/// No monitor connected. The screen shows the address and the PIN.
final class CameraWaiting extends CameraSessionState {
  const CameraWaiting();
}

/// A monitor sent the right PIN and WebRTC is connecting.
final class CameraConnecting extends CameraSessionState {
  const CameraConnecting(this.monitorName);

  final String monitorName;
}

/// Media is flowing to the monitor.
final class CameraStreaming extends CameraSessionState {
  const CameraStreaming(this.monitorName);

  final String monitorName;
}

/// Ties the signaling server to a WebRTC peer on the camera.
///
/// When a monitor joins, a new peer is created with [createPeer], the camera
/// sends the offer (it owns the tracks and the data channel), and candidates
/// flow both ways. When the monitor leaves or is replaced, the peer is closed
/// and the camera goes back to waiting.
///
/// Once the data channel opens, it answers the monitor's heartbeat pings and
/// listens to the microphone, sending a sound event when the baby makes
/// noise (with the settings the monitor sent).
class CameraSession {
  CameraSession({
    required this.server,
    required this.createPeer,
    this.soundSampleInterval = SoundSampler.defaultInterval,
  }) {
    _events = server.events.listen(_onEvent);
  }

  final SignalingServer server;

  /// Creates a peer with the camera's tracks and data channel already added.
  final Future<RtcPeer> Function() createPeer;

  /// How often the microphone level is read.
  final Duration soundSampleInterval;

  /// The live level goes to the monitor once every this many samples
  /// (twice a second by default), as the loudest of them.
  static const int _levelEvery = 2;
  double _levelPeak = 0;
  int _levelCount = 0;

  /// Shared by all monitors, so settings survive a reconnection.
  final _detector = SoundDetector();
  SoundSampler? _sampler;
  StreamSubscription<String>? _channelMessages;
  StreamSubscription<void>? _channelOpened;

  late final StreamSubscription<SignalingServerEvent> _events;
  final _states = StreamController<CameraSessionState>.broadcast();
  CameraSessionState _state = const CameraWaiting();
  Negotiation? _negotiation;
  StreamSubscription<RtcPeerState>? _peerStates;

  /// Bumped for every monitor, so work for an old one is dropped.
  int _generation = 0;

  CameraSessionState get state => _state;

  Stream<CameraSessionState> get states => _states.stream;

  void _setState(CameraSessionState value) {
    _state = value;
    if (!_states.isClosed) _states.add(value);
  }

  Future<void> _onEvent(SignalingServerEvent event) async {
    switch (event) {
      case PeerConnected(:final name):
        await _startPeer(name);
      case PeerMessage(:final message):
        _onMessage(message);
      case PeerDisconnected():
        await _closePeer();
        _setState(const CameraWaiting());
    }
  }

  Future<void> _startPeer(String monitorName) async {
    final generation = ++_generation;
    await _closePeer();
    _setState(CameraConnecting(monitorName));

    final RtcPeer peer;
    try {
      peer = await createPeer();
    } on Object {
      if (generation == _generation) await server.disconnectPeer();
      return;
    }
    if (generation != _generation) {
      await peer.close();
      return;
    }

    final negotiation = Negotiation(peer, _send);
    _negotiation = negotiation;
    final sampler = SoundSampler(
      readStats: peer.microphoneStats,
      detector: _detector,
      onEvent: (event) {
        debugPrint('LullCam camera: sound ${event.level}');
        peer.sendOnChannel(SoundMessage(event).encode());
      },
      onLevel: (level) => _onLevel(peer, level),
      interval: soundSampleInterval,
    );
    _sampler = sampler;
    _channelOpened = peer.channelOpened.listen((_) {
      if (generation == _generation) sampler.start();
    });
    _channelMessages = peer.channelMessages.listen((text) {
      if (generation == _generation) _onChannelMessage(peer, text);
    });
    _peerStates = peer.states.listen((s) {
      if (generation != _generation) return;
      switch (s) {
        case RtcPeerState.connected:
          _setState(CameraStreaming(monitorName));
        case RtcPeerState.failed:
          // Drop the monitor so it notices and reconnects with a fresh peer.
          unawaited(server.disconnectPeer());
        case RtcPeerState.connecting ||
            RtcPeerState.disconnected ||
            RtcPeerState.closed:
          break;
      }
    });

    await negotiation.enqueue(() async {
      final sdp = await peer.createOffer();
      negotiation.sendDescription(OfferMessage(sdp));
    }, onError: (_) => unawaited(server.disconnectPeer()));
  }

  void _onMessage(SignalingMessage message) {
    final negotiation = _negotiation;
    if (negotiation == null) return;
    final peer = negotiation.peer;
    switch (message) {
      case AnswerMessage(:final sdp):
        negotiation.enqueue(
          () => peer.setAnswer(sdp),
          onError: (_) => unawaited(server.disconnectPeer()),
        );
      case IceCandidateMessage():
        // A bad candidate is not fatal: others may still work.
        negotiation.enqueue(() => peer.addCandidate(message), onError: (_) {});
      default:
        break;
    }
  }

  void _onLevel(RtcPeer peer, double level) {
    if (level > _levelPeak) _levelPeak = level;
    if (++_levelCount < _levelEvery) return;
    peer.sendOnChannel(LevelMessage(_levelPeak).encode());
    _levelPeak = 0;
    _levelCount = 0;
  }

  void _onChannelMessage(RtcPeer peer, String text) {
    switch (ChannelMessage.decode(text)) {
      case PingMessage(:final seq):
        peer.sendOnChannel(PongMessage(seq).encode());
      case SoundConfigMessage(:final config):
        debugPrint('LullCam camera: sound config $config');
        _detector.config = config;
      case PongMessage() || SoundMessage() || LevelMessage() || null:
        break;
    }
  }

  void _send(SignalingMessage message) {
    try {
      server.send(message);
    } on StateError {
      // The monitor left in the meantime; PeerDisconnected cleans up.
    }
  }

  Future<void> _closePeer() async {
    final negotiation = _negotiation;
    _negotiation = null;
    _sampler?.stop();
    _sampler = null;
    await _channelOpened?.cancel();
    _channelOpened = null;
    await _channelMessages?.cancel();
    _channelMessages = null;
    await _peerStates?.cancel();
    _peerStates = null;
    await negotiation?.close();
  }

  /// Closes the peer and stops listening. Does not stop the [server].
  Future<void> dispose() async {
    _generation++;
    await _events.cancel();
    await _closePeer();
    await _states.close();
  }
}

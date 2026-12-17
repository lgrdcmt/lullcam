import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;

import '../audio/sound_detection_config.dart';
import '../audio/sound_event.dart';
import '../signaling/signaling_client.dart';
import '../signaling/signaling_exception.dart';
import '../signaling/signaling_message.dart';
import 'channel_message.dart';
import 'heartbeat.dart';
import 'negotiation.dart';
import 'rtc_peer.dart';

/// What the monitor screen shows about the camera.
sealed class MonitorSessionState {
  const MonitorSessionState();
}

/// Signaling is up and WebRTC is negotiating.
final class MonitorConnecting extends MonitorSessionState {
  const MonitorConnecting();
}

/// Media is flowing from the camera.
final class MonitorConnected extends MonitorSessionState {
  const MonitorConnected();
}

/// The connection ended. Unless [reason] is
/// [SignalingDisconnectReason.closedLocally], the parent must be told.
final class MonitorDisconnected extends MonitorSessionState {
  const MonitorDisconnected(this.reason);

  final SignalingDisconnectReason reason;

  /// Whether this was a surprise, to be shown as "Conexão perdida".
  bool get isLost =>
      reason != SignalingDisconnectReason.closedLocally &&
      reason != SignalingDisconnectReason.bye;
}

/// Ties the signaling client to a WebRTC peer on the monitor.
///
/// The camera sends the offer; the monitor answers. Use [MonitorSession.start]
/// right after [SignalingClient.connect] succeeds.
///
/// Once the data channel opens, it sends the sound settings and pings the
/// camera (see [Heartbeat]). No pong for the timeout means the connection is
/// lost, even if WebRTC has not noticed yet. A data channel that does not
/// open within the connect timeout counts as lost too, so a reconnection
/// never hangs on "connecting".
class MonitorSession {
  MonitorSession._(
    this.client,
    RtcPeer peer,
    this._soundConfig,
    Duration heartbeatInterval,
    Duration heartbeatTimeout,
    this._connectTimeout,
  ) {
    _negotiation = Negotiation(peer, _send);
    _heartbeat = Heartbeat(
      send: (ping) => peer.sendOnChannel(ping.encode()),
      onTimeout: () {
        debugPrint('LullCam monitor: heartbeat timeout');
        _finish(SignalingDisconnectReason.connectionLost);
      },
      interval: heartbeatInterval,
      timeout: heartbeatTimeout,
    );
  }

  /// Starts answering the camera over [client] with [peer].
  static MonitorSession start({
    required SignalingClient client,
    required RtcPeer peer,
    SoundDetectionConfig? soundConfig,
    Duration heartbeatInterval = Heartbeat.defaultInterval,
    Duration heartbeatTimeout = Heartbeat.defaultTimeout,
    Duration connectTimeout = defaultConnectTimeout,
  }) {
    final session = MonitorSession._(
      client,
      peer,
      soundConfig ?? SoundDetectionConfig(),
      heartbeatInterval,
      heartbeatTimeout,
      connectTimeout,
    );
    session._listen();
    return session;
  }

  /// How long WebRTC gets to open the data channel. ICE on a local network
  /// takes well under a second; a stuck attempt can otherwise last 30 s.
  static const Duration defaultConnectTimeout = Duration(seconds: 12);

  final SignalingClient client;
  final Duration _connectTimeout;
  Timer? _connectTimer;
  late final Negotiation _negotiation;
  late final StreamSubscription<SignalingMessage> _messages;
  late final StreamSubscription<RtcPeerState> _peerStates;
  late final StreamSubscription<void> _channelOpened;
  late final StreamSubscription<String> _channelMessages;
  late final Heartbeat _heartbeat;
  SoundDetectionConfig _soundConfig;
  final _states = StreamController<MonitorSessionState>.broadcast();
  final _sounds = StreamController<SoundEvent>.broadcast();
  final _levels = StreamController<double>.broadcast();
  MonitorSessionState _state = const MonitorConnecting();

  RtcPeer get peer => _negotiation.peer;

  MonitorSessionState get state => _state;

  Stream<MonitorSessionState> get states => _states.stream;

  /// Noise in the baby's room, reported by the camera.
  Stream<SoundEvent> get sounds => _sounds.stream;

  /// The camera's microphone level, about twice a second.
  Stream<double> get levels => _levels.stream;

  SoundDetectionConfig get soundConfig => _soundConfig;

  /// Sends new sound detection settings to the camera (now, if connected,
  /// and again whenever the data channel opens).
  set soundConfig(SoundDetectionConfig value) {
    _soundConfig = value;
    _sendSoundConfig();
  }

  void _sendSoundConfig() {
    if (_state is MonitorDisconnected) return;
    peer.sendOnChannel(SoundConfigMessage(_soundConfig).encode());
  }

  void _listen() {
    _connectTimer = Timer(_connectTimeout, () {
      debugPrint('LullCam monitor: data channel did not open in time');
      _finish(SignalingDisconnectReason.connectionLost);
    });
    _channelOpened = peer.channelOpened.listen((_) {
      if (_state is MonitorDisconnected) return;
      _connectTimer?.cancel();
      _sendSoundConfig();
      _heartbeat.start();
    });
    _channelMessages = peer.channelMessages.listen(_onChannelMessage);
    _messages = client.messages.listen(_onMessage);
    _peerStates = peer.states.listen((s) {
      switch (s) {
        case RtcPeerState.connected:
          _setState(const MonitorConnected());
        case RtcPeerState.failed:
          _finish(SignalingDisconnectReason.connectionLost);
        case RtcPeerState.connecting ||
            RtcPeerState.disconnected ||
            RtcPeerState.closed:
          break;
      }
    });
    client.done.then(_finish);
  }

  void _setState(MonitorSessionState value) {
    if (_state is MonitorDisconnected) return;
    _state = value;
    if (!_states.isClosed) _states.add(value);
  }

  void _onChannelMessage(String text) {
    if (_state is MonitorDisconnected) return;
    switch (ChannelMessage.decode(text)) {
      case PongMessage pong:
        _heartbeat.onPong(pong);
      case SoundMessage(:final event):
        debugPrint('LullCam monitor: sound ${event.level}');
        if (!_sounds.isClosed) _sounds.add(event);
      case LevelMessage(:final level):
        if (!_levels.isClosed) _levels.add(level);
      case PingMessage() || SoundConfigMessage() || null:
        break;
    }
  }

  void _onMessage(SignalingMessage message) {
    switch (message) {
      case OfferMessage(:final sdp):
        _negotiation.enqueue(() async {
          final answer = await peer.createAnswer(sdp);
          _negotiation.sendDescription(AnswerMessage(answer));
        }, onError: (_) => _finish(SignalingDisconnectReason.protocolError));
      case IceCandidateMessage():
        _negotiation.enqueue(() => peer.addCandidate(message), onError: (_) {});
      default:
        break;
    }
  }

  void _send(SignalingMessage message) {
    if (!client.isConnected) return;
    try {
      client.send(message);
    } on StateError {
      // Closed in the meantime; done reports why.
    }
  }

  Future<void> _finish(SignalingDisconnectReason reason) async {
    if (_state is MonitorDisconnected) return;
    _setState(MonitorDisconnected(reason));
    _connectTimer?.cancel();
    _heartbeat.stop();
    await _channelOpened.cancel();
    await _channelMessages.cancel();
    await _messages.cancel();
    await _peerStates.cancel();
    await _negotiation.close();
    await client.close();
  }

  /// Hangs up on purpose.
  Future<void> close() => _finish(SignalingDisconnectReason.closedLocally);

  Future<void> dispose() async {
    await close();
    await _states.close();
    await _sounds.close();
    await _levels.close();
  }
}

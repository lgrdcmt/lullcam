import 'dart:async';

import '../signaling/signaling_client.dart';
import '../signaling/signaling_exception.dart';
import '../signaling/signaling_message.dart';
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
class MonitorSession {
  MonitorSession._(this.client, RtcPeer peer) {
    _negotiation = Negotiation(peer, _send);
  }

  /// Starts answering the camera over [client] with [peer].
  static MonitorSession start({
    required SignalingClient client,
    required RtcPeer peer,
  }) {
    final session = MonitorSession._(client, peer);
    session._listen();
    return session;
  }

  final SignalingClient client;
  late final Negotiation _negotiation;
  late final StreamSubscription<SignalingMessage> _messages;
  late final StreamSubscription<RtcPeerState> _peerStates;
  final _states = StreamController<MonitorSessionState>.broadcast();
  MonitorSessionState _state = const MonitorConnecting();

  RtcPeer get peer => _negotiation.peer;

  MonitorSessionState get state => _state;

  Stream<MonitorSessionState> get states => _states.stream;

  void _listen() {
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
  }
}

import '../signaling/signaling_message.dart';

/// Connection state of a [RtcPeer], simplified from the WebRTC states.
enum RtcPeerState {
  /// Created, or negotiating, but media is not flowing yet.
  connecting,

  /// Media is flowing.
  connected,

  /// The network path was lost. WebRTC may still recover on its own.
  disconnected,

  /// The connection failed and will not recover.
  failed,

  /// Closed on purpose.
  closed,
}

/// The part of a WebRTC peer connection the sessions need.
///
/// Keeping it this small lets [CameraSession] and [MonitorSession] be tested
/// with a fake, without a device. The real implementation is `WebRtcPeer`.
abstract interface class RtcPeer {
  /// ICE candidates found locally, to be sent to the other side.
  Stream<IceCandidateMessage> get localCandidates;

  /// Connection state changes.
  Stream<RtcPeerState> get states;

  /// Creates an offer, sets it as the local description and returns its SDP.
  Future<String> createOffer();

  /// Sets [offerSdp] as the remote description, then creates an answer, sets
  /// it as the local description and returns its SDP.
  Future<String> createAnswer(String offerSdp);

  /// Sets [answerSdp] as the remote description.
  Future<void> setAnswer(String answerSdp);

  /// Adds a candidate received from the other side.
  Future<void> addCandidate(IceCandidateMessage candidate);

  /// Closes the connection and releases it. Safe to call more than once.
  Future<void> close();
}

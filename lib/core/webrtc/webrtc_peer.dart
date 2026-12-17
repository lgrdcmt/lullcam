import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../signaling/signaling_message.dart';
import 'media_config.dart';
import 'rtc_peer.dart';

/// [RtcPeer] backed by `flutter_webrtc`.
class WebRtcPeer implements RtcPeer {
  WebRtcPeer._(this._pc) {
    _pc.onIceCandidate = (c) {
      final candidate = c.candidate;
      if (candidate == null || candidate.isEmpty) return;
      _candidates.add(
        IceCandidateMessage(
          candidate: candidate,
          sdpMid: c.sdpMid,
          sdpMLineIndex: c.sdpMLineIndex,
        ),
      );
    };
    _pc.onConnectionState = (s) {
      final mapped = switch (s) {
        RTCPeerConnectionState.RTCPeerConnectionStateConnected =>
          RtcPeerState.connected,
        RTCPeerConnectionState.RTCPeerConnectionStateDisconnected =>
          RtcPeerState.disconnected,
        RTCPeerConnectionState.RTCPeerConnectionStateFailed =>
          RtcPeerState.failed,
        RTCPeerConnectionState.RTCPeerConnectionStateClosed =>
          RtcPeerState.closed,
        RTCPeerConnectionState.RTCPeerConnectionStateNew ||
        RTCPeerConnectionState.RTCPeerConnectionStateConnecting =>
          RtcPeerState.connecting,
      };
      if (!_states.isClosed) _states.add(mapped);
    };
  }

  final RTCPeerConnection _pc;
  final _candidates = StreamController<IceCandidateMessage>.broadcast();
  final _states = StreamController<RtcPeerState>.broadcast();
  final _remoteStreams = StreamController<MediaStream>.broadcast();
  bool _closed = false;

  /// Data channel opened by the camera, or received by the monitor.
  RTCDataChannel? dataChannel;

  /// Creates the camera's peer: sends every track of [localStream] and opens
  /// the data channel.
  static Future<WebRtcPeer> camera(MediaStream localStream) async {
    final pc = await createPeerConnection(MediaConfig.peerConfiguration);
    final peer = WebRtcPeer._(pc);
    for (final track in localStream.getTracks()) {
      await pc.addTrack(track, localStream);
    }
    peer.dataChannel = await pc.createDataChannel(
      MediaConfig.dataChannelLabel,
      RTCDataChannelInit()..ordered = true,
    );
    return peer;
  }

  /// Creates the monitor's peer, which only receives.
  static Future<WebRtcPeer> monitor() async {
    final pc = await createPeerConnection(MediaConfig.peerConfiguration);
    final peer = WebRtcPeer._(pc);
    pc.onTrack = (event) {
      if (event.streams.isNotEmpty && !peer._remoteStreams.isClosed) {
        peer._remoteStreams.add(event.streams.first);
      }
    };
    pc.onDataChannel = (channel) => peer.dataChannel = channel;
    return peer;
  }

  /// Streams received from the camera (monitor side). The same stream may be
  /// reported once per track.
  Stream<MediaStream> get remoteStreams => _remoteStreams.stream;

  @override
  Stream<IceCandidateMessage> get localCandidates => _candidates.stream;

  @override
  Stream<RtcPeerState> get states => _states.stream;

  @override
  Future<String> createOffer() async {
    final offer = await _pc.createOffer();
    await _pc.setLocalDescription(offer);
    return offer.sdp!;
  }

  @override
  Future<String> createAnswer(String offerSdp) async {
    await _pc.setRemoteDescription(RTCSessionDescription(offerSdp, 'offer'));
    final answer = await _pc.createAnswer();
    await _pc.setLocalDescription(answer);
    return answer.sdp!;
  }

  @override
  Future<void> setAnswer(String answerSdp) =>
      _pc.setRemoteDescription(RTCSessionDescription(answerSdp, 'answer'));

  @override
  Future<void> addCandidate(IceCandidateMessage candidate) => _pc.addCandidate(
    RTCIceCandidate(
      candidate.candidate,
      candidate.sdpMid,
      candidate.sdpMLineIndex,
    ),
  );

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _pc.onIceCandidate = null;
    _pc.onConnectionState = null;
    _pc.onTrack = null;
    await dataChannel?.close();
    await _pc.close();
    await _pc.dispose();
    await _candidates.close();
    await _states.close();
    await _remoteStreams.close();
  }
}

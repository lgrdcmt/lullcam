import 'dart:async';

import '../signaling/signaling_message.dart';
import 'rtc_peer.dart';

/// Shared plumbing for both sides of the offer/answer exchange.
///
/// - Messages from the other side are handled one at a time, in order, so a
///   candidate is never added before the description it belongs to is set.
/// - Local candidates found before our own offer or answer was sent are held
///   back, so the other side never gets a candidate before the description.
class Negotiation {
  Negotiation(this.peer, this._send) {
    _candidates = peer.localCandidates.listen(_onLocalCandidate);
  }

  final RtcPeer peer;
  final void Function(SignalingMessage message) _send;

  late final StreamSubscription<IceCandidateMessage> _candidates;
  final _held = <IceCandidateMessage>[];
  bool _descriptionSent = false;
  bool _closed = false;
  Future<void> _queue = Future.value();

  /// Runs [task] after every task queued before it.
  ///
  /// Errors are reported to [onError] and do not stop the queue.
  Future<void> enqueue(
    Future<void> Function() task, {
    required void Function(Object error) onError,
  }) {
    return _queue = _queue.then((_) async {
      if (_closed) return;
      try {
        await task();
      } on Object catch (e) {
        if (!_closed) onError(e);
      }
    });
  }

  /// Sends our offer or answer, then any candidates held back so far.
  void sendDescription(SignalingMessage description) {
    if (_closed) return;
    _send(description);
    _descriptionSent = true;
    for (final candidate in _held) {
      _send(candidate);
    }
    _held.clear();
  }

  void _onLocalCandidate(IceCandidateMessage candidate) {
    if (_closed) return;
    if (_descriptionSent) {
      _send(candidate);
    } else {
      _held.add(candidate);
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _held.clear();
    await _candidates.cancel();
    await peer.close();
  }
}

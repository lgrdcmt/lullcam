import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/signaling/signaling.dart';

const _pin = '042137';

/// Opens a raw WebSocket to [server] to send things a well behaved client
/// never would.
Future<WebSocket> _rawSocket(SignalingServer server) =>
    WebSocket.connect('ws://127.0.0.1:${server.port}/');

/// Collects every message from [socket] until it closes.
Future<List<Map<String, Object?>>> _drain(WebSocket socket) async => [
  await for (final data in socket)
    jsonDecode(data as String) as Map<String, Object?>,
];

void main() {
  late SignalingServer server;
  late List<SignalingServerEvent> events;
  late StreamSubscription<SignalingServerEvent> subscription;

  Future<void> startServer({PinAttemptGuard? guard, Duration? authTimeout}) {
    server = SignalingServer(
      pin: _pin,
      cameraName: 'Quarto do bebê',
      guard: guard,
      authTimeout: authTimeout ?? const Duration(seconds: 10),
    );
    events = [];
    subscription = server.events.listen(events.add);
    return server.start(address: InternetAddress.loopbackIPv4);
  }

  Future<SignalingClient> connect({
    String pin = _pin,
    String name = 'iPhone',
  }) => SignalingClient.connect(
    host: '127.0.0.1',
    port: server.port,
    pin: pin,
    name: name,
    timeout: const Duration(seconds: 2),
  );

  /// Waits until [events] has an event of type [T].
  Future<T> nextEvent<T extends SignalingServerEvent>() async {
    for (var i = 0; i < 200; i++) {
      final found = events.whereType<T>();
      if (found.isNotEmpty) {
        final event = found.first;
        events.remove(event);
        return event;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    throw TimeoutException('No $T event; got $events');
  }

  Matcher throwsSignaling(SignalingErrorCode code) =>
      throwsA(isA<SignalingException>().having((e) => e.code, 'code', code));

  tearDown(() async {
    await server.stop();
    await subscription.cancel();
  });

  group('pairing', () {
    setUp(startServer);

    test('right PIN connects both sides', () async {
      final client = await connect();

      expect(client.cameraName, 'Quarto do bebê');
      expect(client.isConnected, isTrue);
      expect((await nextEvent<PeerConnected>()).name, 'iPhone');
      expect(server.hasPeer, isTrue);
      expect(server.peerName, 'iPhone');
      await client.close();
    });

    test('wrong PIN is refused', () async {
      await expectLater(
        connect(pin: '000000'),
        throwsSignaling(SignalingErrorCode.invalidPin),
      );
      expect(server.hasPeer, isFalse);
      expect(events, isEmpty);
    });

    test('malformed PIN is refused without touching the network', () async {
      await expectLater(
        connect(pin: '12 34'),
        throwsSignaling(SignalingErrorCode.invalidPin),
      );
    });

    test('unreachable camera', () async {
      final port = server.port;
      await server.stop();
      await expectLater(
        SignalingClient.connect(
          host: '127.0.0.1',
          port: port,
          pin: _pin,
          name: 'iPhone',
          timeout: const Duration(seconds: 2),
        ),
        throwsSignaling(SignalingErrorCode.unreachable),
      );
    });

    test('plain HTTP requests are refused', () async {
      final http = HttpClient();
      final request = await http.get('127.0.0.1', server.port, '/');
      final response = await request.close();
      expect(response.statusCode, HttpStatus.badRequest);
      http.close(force: true);
    });
  });

  group('brute force protection', () {
    test('locks after too many wrong PINs, even for the right one', () async {
      var now = DateTime(2026);
      await startServer(
        guard: PinAttemptGuard(maxFailures: 3, clock: () => now),
      );

      for (var i = 0; i < 3; i++) {
        await expectLater(
          connect(pin: '99999$i'),
          throwsSignaling(SignalingErrorCode.invalidPin),
        );
      }
      await expectLater(
        connect(),
        throwsA(
          isA<SignalingException>()
              .having((e) => e.code, 'code', SignalingErrorCode.locked)
              .having(
                (e) => e.retryAfter,
                'retryAfter',
                const Duration(seconds: 30),
              ),
        ),
      );

      now = now.add(const Duration(seconds: 30));
      final client = await connect();
      expect(client.isConnected, isTrue);
      await client.close();
    });
  });

  group('handshake errors', () {
    test('closes connections that never authenticate', () async {
      await startServer(authTimeout: const Duration(milliseconds: 100));
      final socket = await _rawSocket(server);
      final received = await _drain(socket);
      expect(received.single['code'], 'timeout');
      expect(socket.closeCode, WebSocketStatus.policyViolation);
    });

    test('rejects garbage', () async {
      await startServer();
      final socket = await _rawSocket(server);
      socket.add('not json');
      expect((await _drain(socket)).single['code'], 'protocol_error');
    });

    test('rejects session messages before the PIN', () async {
      await startServer();
      final socket = await _rawSocket(server);
      socket.add(const OfferMessage('v=0').encode());
      expect((await _drain(socket)).single['code'], 'protocol_error');
      expect(events, isEmpty);
    });

    test('rejects other protocol versions', () async {
      await startServer();
      final socket = await _rawSocket(server);
      socket.add(
        const HelloMessage(version: 99, pin: _pin, name: 'x').encode(),
      );
      expect((await _drain(socket)).single['code'], 'unsupported_version');
    });

    test('rejects oversized messages', () async {
      await startServer();
      final socket = await _rawSocket(server);
      socket.add(HelloMessage(pin: _pin, name: 'x' * (70 * 1024)).encode());
      expect((await _drain(socket)).single['code'], 'protocol_error');
    });
  });

  group('session', () {
    setUp(startServer);

    test('exchanges offer, answer and ICE candidates', () async {
      final client = await connect();
      await nextEvent<PeerConnected>();
      final received = <SignalingMessage>[];
      client.messages.listen(received.add);

      const offer = OfferMessage('v=0 offer');
      const cameraCandidate = IceCandidateMessage(
        candidate: 'candidate:1 1 udp 1 192.168.0.10 5000 typ host',
        sdpMid: '0',
        sdpMLineIndex: 0,
      );
      server.send(offer);
      server.send(cameraCandidate);

      const answer = AnswerMessage('v=0 answer');
      const monitorCandidate = IceCandidateMessage(
        candidate: 'candidate:2 1 udp 1 192.168.0.11 6000 typ host',
        sdpMid: '0',
        sdpMLineIndex: 0,
      );
      client.send(answer);
      client.send(monitorCandidate);

      expect((await nextEvent<PeerMessage>()).message, answer);
      expect((await nextEvent<PeerMessage>()).message, monitorCandidate);
      expect(received, [offer, cameraCandidate]);
      await client.close();
    });

    test('an offer sent right after the welcome is not lost', () async {
      final sub = server.events.listen((event) {
        if (event is PeerConnected) server.send(const OfferMessage('early'));
      });
      final client = await connect();
      // Listen only after connect() returned.
      expect(await client.messages.first, const OfferMessage('early'));
      await sub.cancel();
      await client.close();
    });

    test('monitor goodbye is reported as bye', () async {
      final client = await connect();
      await nextEvent<PeerConnected>();
      await client.close();
      expect(
        (await nextEvent<PeerDisconnected>()).reason,
        SignalingDisconnectReason.bye,
      );
      expect(server.hasPeer, isFalse);
      expect(await client.done, SignalingDisconnectReason.closedLocally);
    });

    test('camera goodbye is reported as bye', () async {
      final client = await connect();
      await nextEvent<PeerConnected>();
      await server.disconnectPeer();
      expect(await client.done, SignalingDisconnectReason.bye);
      expect(
        (await nextEvent<PeerDisconnected>()).reason,
        SignalingDisconnectReason.closedLocally,
      );
    });

    test('monitor vanishing is reported as connection lost', () async {
      final socket = await _rawSocket(server);
      socket.add(const HelloMessage(pin: _pin, name: 'raw').encode());
      await nextEvent<PeerConnected>();
      await socket.close();
      expect(
        (await nextEvent<PeerDisconnected>()).reason,
        SignalingDisconnectReason.connectionLost,
      );
    });

    test('a new monitor replaces the old one', () async {
      final first = await connect(name: 'old');
      await nextEvent<PeerConnected>();
      final second = await connect(name: 'new');

      expect(await first.done, SignalingDisconnectReason.replaced);
      expect(
        (await nextEvent<PeerDisconnected>()).reason,
        SignalingDisconnectReason.replaced,
      );
      expect((await nextEvent<PeerConnected>()).name, 'new');
      expect(server.peerName, 'new');

      // Only the new monitor's messages get through.
      second.send(const AnswerMessage('from new'));
      expect(
        (await nextEvent<PeerMessage>()).message,
        const AnswerMessage('from new'),
      );
      await second.close();
    });

    test('send without a monitor throws', () {
      expect(
        () => server.send(const OfferMessage('x')),
        throwsA(isA<StateError>()),
      );
    });

    test('handshake messages cannot be sent by hand', () async {
      final client = await connect();
      expect(
        () => client.send(const HelloMessage(pin: _pin, name: 'x')),
        throwsArgumentError,
      );
      await nextEvent<PeerConnected>();
      expect(
        () => server.send(const WelcomeMessage(name: 'x')),
        throwsArgumentError,
      );
      await client.close();
    });
  });

  test('camera vanishing is reported as connection lost', () async {
    // A fake camera that accepts the PIN and then drops the socket.
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      await socket.first;
      socket.add(const WelcomeMessage(name: 'fake').encode());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await socket.close();
    });
    // Keep the shared tearDown happy.
    await startServer();

    final client = await SignalingClient.connect(
      host: '127.0.0.1',
      port: http.port,
      pin: _pin,
      name: 'iPhone',
    );
    expect(await client.done, SignalingDisconnectReason.connectionLost);
    expect(client.isConnected, isFalse);
    await http.close(force: true);
  });
}

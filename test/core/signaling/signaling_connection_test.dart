import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lullcam/core/pairing/credentials.dart';
import 'package:lullcam/core/signaling/signaling.dart';

const _pin = '042137';
const _nonce = 'monitor-nonce-0123456789';

HelloMessage _hello({
  int version = signalingProtocolVersion,
  String name = 'raw',
  String deviceId = 'raw-monitor',
  String? pin = _pin,
  String? proof,
}) => HelloMessage(
  version: version,
  name: name,
  deviceId: deviceId,
  nonce: _nonce,
  pin: pin,
  proof: proof,
);

/// Opens a raw WebSocket to [server] to send things a well behaved client
/// never would.
Future<WebSocket> _rawSocket(SignalingServer server) =>
    WebSocket.connect('ws://127.0.0.1:${server.port}/');

/// Collects every message from [socket] until it closes, without the
/// challenge the camera always sends first.
Future<List<Map<String, Object?>>> _drain(WebSocket socket) async => [
  await for (final data in socket)
    if (jsonDecode(data as String) case final Map<String, Object?> json
        when json['type'] != ChallengeMessage.typeName)
      json,
];

void main() {
  late SignalingServer server;
  late InMemoryPairedMonitors paired;
  late List<SignalingServerEvent> events;
  late StreamSubscription<SignalingServerEvent> subscription;

  Future<void> startServer({PinAttemptGuard? guard, Duration? authTimeout}) {
    paired = InMemoryPairedMonitors();
    server = SignalingServer(
      pin: _pin,
      cameraName: 'Quarto do bebê',
      cameraId: 'camera-1',
      pairedMonitors: paired,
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
    String deviceId = 'monitor-1',
    MonitorAuth? auth,
    String? expectedCameraId,
  }) => SignalingClient.connect(
    host: '127.0.0.1',
    port: server.port,
    deviceId: deviceId,
    name: name,
    auth: auth ?? PinAuth(pin),
    expectedCameraId: expectedCameraId,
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

    test('right PIN connects both sides and pairs them', () async {
      final client = await connect();

      expect(client.cameraName, 'Quarto do bebê');
      expect(client.cameraId, 'camera-1');
      expect(client.isConnected, isTrue);
      expect(client.newlyPaired, isTrue);
      expect(client.secret, hasLength(secretLength));
      expect(paired.secretFor('monitor-1'), client.secret);
      final event = await nextEvent<PeerConnected>();
      expect(event.name, 'iPhone');
      expect(event.monitorId, 'monitor-1');
      expect(event.newlyPaired, isTrue);
      expect(server.hasPeer, isTrue);
      expect(server.peerName, 'iPhone');
      expect(server.peerId, 'monitor-1');
      await client.close();
    });

    test('a paired monitor comes back with its secret, no PIN', () async {
      final first = await connect();
      final secret = first.secret;
      await first.close();
      await nextEvent<PeerConnected>();

      final again = await connect(
        auth: SecretAuth(secret),
        expectedCameraId: 'camera-1',
      );
      expect(again.newlyPaired, isFalse);
      expect(again.secret, secret);
      final event = await nextEvent<PeerConnected>();
      expect(event.newlyPaired, isFalse);
      expect(event.monitorId, 'monitor-1');
      await again.close();
    });

    test('the secret also works after the camera changes its PIN', () async {
      final first = await connect();
      final secret = first.secret;
      await first.close();
      await server.stop();

      // The camera reopens: same id and pairings, new PIN and port.
      server = SignalingServer(
        pin: '999999',
        cameraName: 'Quarto do bebê',
        cameraId: 'camera-1',
        pairedMonitors: paired,
      );
      await server.start(address: InternetAddress.loopbackIPv4);
      final again = await connect(auth: SecretAuth(secret));
      expect(again.isConnected, isTrue);
      await again.close();
    });

    test('a forgotten monitor is told it is not paired', () async {
      final first = await connect();
      final secret = first.secret;
      await first.close();
      paired.forget('monitor-1');

      await expectLater(
        connect(auth: SecretAuth(secret)),
        throwsSignaling(SignalingErrorCode.notPaired),
      );
    });

    test('a wrong secret is refused', () async {
      await (await connect()).close();
      await expectLater(
        connect(auth: SecretAuth(generateSecret())),
        throwsSignaling(SignalingErrorCode.invalidProof),
      );
      expect(server.hasPeer, isFalse);
    });

    test('wrong secrets do not lock PIN pairing', () async {
      await (await connect()).close();
      for (var i = 0; i < 6; i++) {
        await expectLater(
          connect(auth: SecretAuth(generateSecret())),
          throwsSignaling(SignalingErrorCode.invalidProof),
        );
      }
      final client = await connect(deviceId: 'monitor-2');
      expect(client.isConnected, isTrue);
      await client.close();
    });

    test('another camera at the expected address is detected', () async {
      await expectLater(
        connect(expectedCameraId: 'some-other-camera'),
        throwsSignaling(SignalingErrorCode.wrongCamera),
      );
      expect(events, isEmpty);
    });

    test('forgetting the connected monitor drops it', () async {
      final client = await connect();
      await nextEvent<PeerConnected>();
      await server.disconnectMonitor('someone-else');
      expect(server.hasPeer, isTrue);
      await server.disconnectMonitor('monitor-1');
      expect(await client.done, SignalingDisconnectReason.bye);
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
          deviceId: 'monitor-1',
          auth: const PinAuth(_pin),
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
      socket.add(_hello(version: 99).encode());
      expect((await _drain(socket)).single['code'], 'unsupported_version');
    });

    test('rejects oversized messages', () async {
      await startServer();
      final socket = await _rawSocket(server);
      socket.add(_hello(name: 'x' * (70 * 1024)).encode());
      expect((await _drain(socket)).single['code'], 'protocol_error');
    });

    test('rejects a hello with both or neither PIN and proof', () async {
      await startServer();
      for (final hello in [_hello(pin: null), _hello(proof: 'abc')]) {
        final socket = await _rawSocket(server);
        socket.add(hello.encode());
        expect((await _drain(socket)).single['code'], 'protocol_error');
      }
    });

    test('sends the challenge first', () async {
      await startServer();
      final socket = await _rawSocket(server);
      final first = SignalingMessage.decode(await socket.first as String);
      expect(
        first,
        isA<ChallengeMessage>()
            .having((m) => m.cameraId, 'cameraId', 'camera-1')
            .having((m) => m.nonce.length, 'nonce', greaterThan(16)),
      );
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
      socket.add(_hello().encode());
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
      final second = await connect(name: 'new', deviceId: 'monitor-2');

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
      expect(() => client.send(_hello()), throwsArgumentError);
      await nextEvent<PeerConnected>();
      expect(
        () => server.send(const WelcomeMessage(name: 'x', proof: 'x')),
        throwsArgumentError,
      );
      await client.close();
    });
  });

  test('camera vanishing is reported as connection lost', () async {
    // A fake camera that accepts the monitor and then drops the socket.
    final secret = generateSecret();
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(
        const ChallengeMessage(
          cameraId: 'fake',
          nonce: 'camera-nonce',
        ).encode(),
      );
      final hello =
          SignalingMessage.decode(await socket.first as String) as HelloMessage;
      socket.add(
        WelcomeMessage(
          name: 'fake',
          proof: computeProof(
            secret: secret,
            role: ProofRole.camera,
            cameraId: 'fake',
            monitorId: hello.deviceId,
            cameraNonce: 'camera-nonce',
            monitorNonce: hello.nonce,
          ),
        ).encode(),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await socket.close();
    });
    // Keep the shared tearDown happy.
    await startServer();

    final client = await SignalingClient.connect(
      host: '127.0.0.1',
      port: http.port,
      deviceId: 'monitor-1',
      auth: SecretAuth(secret),
      name: 'iPhone',
    );
    expect(await client.done, SignalingDisconnectReason.connectionLost);
    expect(client.isConnected, isFalse);
    await http.close(force: true);
  });

  test('a camera that cannot prove the secret is refused', () async {
    // Answers at the right address with the right id, but does not know the
    // secret (e.g. someone else announcing the same camera id).
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.add(
        const ChallengeMessage(cameraId: 'cam', nonce: 'camera-nonce').encode(),
      );
      await socket.first;
      socket.add(const WelcomeMessage(name: 'fake', proof: 'nope').encode());
    });
    await startServer();

    await expectLater(
      SignalingClient.connect(
        host: '127.0.0.1',
        port: http.port,
        deviceId: 'monitor-1',
        auth: SecretAuth(generateSecret()),
        name: 'iPhone',
        expectedCameraId: 'cam',
      ),
      throwsSignaling(SignalingErrorCode.wrongCamera),
    );
    await http.close(force: true);
  });
}

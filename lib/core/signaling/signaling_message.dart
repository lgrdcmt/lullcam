import 'dart:convert';

/// Version of the signaling protocol spoken by this build.
///
/// Bump it on breaking changes so that a camera and a monitor running
/// different app versions fail with a clear error instead of misbehaving.
const int signalingProtocolVersion = 1;

/// Error codes sent by the camera in an [ErrorMessage].
enum SignalingErrorCode {
  /// The PIN sent in [HelloMessage] does not match the camera's PIN.
  invalidPin('invalid_pin'),

  /// Too many wrong PINs; the camera refuses new attempts for a while.
  locked('locked'),

  /// The monitor speaks a protocol version the camera does not support.
  unsupportedVersion('unsupported_version'),

  /// The message was malformed or not allowed at this point.
  protocolError('protocol_error'),

  /// The monitor took too long to authenticate.
  timeout('timeout'),

  /// Another monitor authenticated with the right PIN and took over.
  replaced('replaced'),

  /// Client side only: the camera could not be reached.
  unreachable('unreachable'),

  /// Any code this build does not know about.
  unknown('unknown');

  const SignalingErrorCode(this.wireName);

  /// The value used in the JSON payload.
  final String wireName;

  /// Parses [value], falling back to [unknown] for codes from newer versions.
  static SignalingErrorCode fromWire(String value) {
    for (final code in values) {
      if (code.wireName == value) return code;
    }
    return unknown;
  }
}

/// A message exchanged over the signaling WebSocket.
///
/// Every message is a JSON object with a `type` field. The flow is:
///
/// 1. monitor -> camera: [HelloMessage] with the PIN
/// 2. camera -> monitor: [WelcomeMessage] or [ErrorMessage] (then close)
/// 3. both ways: [OfferMessage], [AnswerMessage], [IceCandidateMessage]
/// 4. either side: [ByeMessage] before closing on purpose
sealed class SignalingMessage {
  const SignalingMessage();

  /// The `type` field of the JSON payload.
  String get type;

  /// The JSON object for this message, without encoding.
  Map<String, Object?> toJson();

  /// Encodes this message as a JSON string ready to send.
  String encode() => jsonEncode(toJson());

  /// Decodes a JSON string received from the socket.
  ///
  /// Throws a [FormatException] if [raw] is not valid JSON, is not an object,
  /// has an unknown `type` or is missing a required field.
  static SignalingMessage decode(String raw) {
    final Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException catch (e) {
      throw FormatException('Invalid JSON: ${e.message}');
    }
    if (json is! Map<String, Object?>) {
      throw const FormatException('Message must be a JSON object');
    }
    return fromJson(json);
  }

  /// Builds a message from an already decoded JSON object.
  static SignalingMessage fromJson(Map<String, Object?> json) {
    final type = _string(json, 'type');
    return switch (type) {
      HelloMessage.typeName => HelloMessage(
        version: _int(json, 'version'),
        pin: _string(json, 'pin'),
        name: _string(json, 'name'),
      ),
      WelcomeMessage.typeName => WelcomeMessage(
        version: _int(json, 'version'),
        name: _string(json, 'name'),
      ),
      ErrorMessage.typeName => ErrorMessage(
        code: SignalingErrorCode.fromWire(_string(json, 'code')),
        message: _optionalString(json, 'message'),
        retryAfter: switch (_optionalInt(json, 'retryAfterMs')) {
          null => null,
          final ms => Duration(milliseconds: ms),
        },
      ),
      OfferMessage.typeName => OfferMessage(_string(json, 'sdp')),
      AnswerMessage.typeName => AnswerMessage(_string(json, 'sdp')),
      IceCandidateMessage.typeName => IceCandidateMessage(
        candidate: _string(json, 'candidate'),
        sdpMid: _optionalString(json, 'sdpMid'),
        sdpMLineIndex: _optionalInt(json, 'sdpMLineIndex'),
      ),
      ByeMessage.typeName => const ByeMessage(),
      _ => throw FormatException('Unknown message type: $type'),
    };
  }

  static String _string(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value is String) return value;
    throw FormatException('Field "$key" must be a string');
  }

  static String? _optionalString(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value == null || value is String) return value as String?;
    throw FormatException('Field "$key" must be a string');
  }

  static int _int(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value is int) return value;
    throw FormatException('Field "$key" must be an integer');
  }

  static int? _optionalInt(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value == null || value is int) return value as int?;
    throw FormatException('Field "$key" must be an integer');
  }
}

/// First message from the monitor: proves it knows the PIN.
final class HelloMessage extends SignalingMessage {
  const HelloMessage({
    this.version = signalingProtocolVersion,
    required this.pin,
    required this.name,
  });

  static const typeName = 'hello';

  final int version;
  final String pin;

  /// Human readable name of the monitor device, e.g. "iPhone".
  final String name;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'version': version,
    'pin': pin,
    'name': name,
  };

  /// Never print the PIN in logs.
  @override
  String toString() => 'HelloMessage(version: $version, name: $name)';
}

/// The camera accepted the PIN.
final class WelcomeMessage extends SignalingMessage {
  const WelcomeMessage({
    this.version = signalingProtocolVersion,
    required this.name,
  });

  static const typeName = 'welcome';

  final int version;

  /// Human readable name of the camera, e.g. "Quarto do bebê".
  final String name;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'version': version,
    'name': name,
  };

  @override
  bool operator ==(Object other) =>
      other is WelcomeMessage && other.version == version && other.name == name;

  @override
  int get hashCode => Object.hash(type, version, name);

  @override
  String toString() => 'WelcomeMessage(version: $version, name: $name)';
}

/// The camera refused the monitor. The socket is closed right after it.
final class ErrorMessage extends SignalingMessage {
  const ErrorMessage({required this.code, this.message, this.retryAfter});

  static const typeName = 'error';

  final SignalingErrorCode code;
  final String? message;

  /// For [SignalingErrorCode.locked]: how long until a new attempt is allowed.
  final Duration? retryAfter;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'code': code.wireName,
    if (message != null) 'message': message,
    if (retryAfter != null) 'retryAfterMs': retryAfter!.inMilliseconds,
  };

  @override
  bool operator ==(Object other) =>
      other is ErrorMessage &&
      other.code == code &&
      other.message == message &&
      other.retryAfter == retryAfter;

  @override
  int get hashCode => Object.hash(type, code, message, retryAfter);

  @override
  String toString() =>
      'ErrorMessage(code: ${code.wireName}, message: $message, '
      'retryAfter: $retryAfter)';
}

/// An SDP offer (maps to `RTCSessionDescription(sdp, 'offer')`).
final class OfferMessage extends SignalingMessage {
  const OfferMessage(this.sdp);

  static const typeName = 'offer';

  final String sdp;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toJson() => {'type': type, 'sdp': sdp};

  @override
  bool operator ==(Object other) => other is OfferMessage && other.sdp == sdp;

  @override
  int get hashCode => Object.hash(type, sdp);

  @override
  String toString() => 'OfferMessage(${sdp.length} chars)';
}

/// An SDP answer (maps to `RTCSessionDescription(sdp, 'answer')`).
final class AnswerMessage extends SignalingMessage {
  const AnswerMessage(this.sdp);

  static const typeName = 'answer';

  final String sdp;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toJson() => {'type': type, 'sdp': sdp};

  @override
  bool operator ==(Object other) => other is AnswerMessage && other.sdp == sdp;

  @override
  int get hashCode => Object.hash(type, sdp);

  @override
  String toString() => 'AnswerMessage(${sdp.length} chars)';
}

/// A trickled ICE candidate (maps to `RTCIceCandidate`).
final class IceCandidateMessage extends SignalingMessage {
  const IceCandidateMessage({
    required this.candidate,
    this.sdpMid,
    this.sdpMLineIndex,
  });

  static const typeName = 'candidate';

  final String candidate;
  final String? sdpMid;
  final int? sdpMLineIndex;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'candidate': candidate,
    'sdpMid': sdpMid,
    'sdpMLineIndex': sdpMLineIndex,
  };

  @override
  bool operator ==(Object other) =>
      other is IceCandidateMessage &&
      other.candidate == candidate &&
      other.sdpMid == sdpMid &&
      other.sdpMLineIndex == sdpMLineIndex;

  @override
  int get hashCode => Object.hash(type, candidate, sdpMid, sdpMLineIndex);

  @override
  String toString() => 'IceCandidateMessage($candidate)';
}

/// Sent before closing on purpose, so the other side does not treat the
/// disconnection as a lost connection.
final class ByeMessage extends SignalingMessage {
  const ByeMessage();

  static const typeName = 'bye';

  @override
  String get type => typeName;

  @override
  Map<String, Object?> toJson() => {'type': type};

  @override
  bool operator ==(Object other) => other is ByeMessage;

  @override
  int get hashCode => type.hashCode;

  @override
  String toString() => 'ByeMessage()';
}

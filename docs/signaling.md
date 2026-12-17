# Signaling protocol

The camera runs a WebSocket server (`lib/core/signaling/signaling_server.dart`)
and the monitor connects to it (`lib/core/signaling/signaling_client.dart`).
Every frame is a UTF-8 JSON object with a `type` field. Protocol version: **2**.

## Pairing once

The first time, the monitor proves it can see the camera screen with the
**PIN** (typed, or read from the QR code). The camera answers with a random
**pairing secret** (32 bytes) that both sides store: the camera in
`CameraPairings`, the monitor in `MonitorPairings`, both in the iOS Keychain or
Android's Keystore-backed storage (`flutter_secure_storage`).

From then on the monitor proves it knows the secret with an HMAC over fresh
nonces, so the secret never goes over the network again and the PIN can change
every time the camera opens. The camera proves the same back, so the monitor
knows it reached the camera it paired with.

Each device has a random, stable id (16 bytes, base64url) created on first
use. The camera announces its id over mDNS and in the QR code, so the monitor
recognizes a paired camera even when its IP address or port changes.

## Flow

```
Monitor                                   Camera
   | <-- {"type":"challenge","version":2,     |   as soon as the socket opens
   |      "cameraId":"…","nonce":"…"} ------- |
   |                                          |
   | first time:                              |
   | -- {"type":"hello","version":2,          |
   |     "name":"iPhone","deviceId":"…",      |
   |     "nonce":"…","pin":"042137"} -------> |
   | <-- {"type":"welcome","version":2,       |   PIN ok: monitor saved
   |      "name":"Quarto do bebê",            |
   |      "secret":"…","proof":"…"} --------- |
   |                                          |
   | already paired:                          |
   | -- {"type":"hello", …,"proof":"…"} ----> |
   | <-- {"type":"welcome", …,"proof":"…"} -- |   proof ok
   |                                          |
   |            or                            |
   | <-- {"type":"error","code":"…"} -------- |   refused, socket closed (1008)
   |                                          |
   | <-- {"type":"offer","sdp":"..."} ------- |
   | -- {"type":"answer","sdp":"..."} ------> |
   | <-> {"type":"candidate","candidate":"...",
   |      "sdpMid":"0","sdpMLineIndex":0} <-> |
   |                                          |
   | <-> {"type":"bye"} (closing on purpose)  |
```

Proofs are `base64url(HMAC-SHA256(secret, m))` with
`m = "lullcam/2|<role>|<cameraId>|<monitorId>|<cameraNonce>|<monitorNonce>"`,
where `role` is `monitor` in the hello and `camera` in the welcome. Binding
both nonces and both ids means a proof cannot be replayed on another
connection or reflected back by the other side.

The library does not decide who sends the offer. The plan is for the camera
to create it when it sees `PeerConnected`, since it owns the tracks and the
data channel. Messages map directly to `flutter_webrtc`:
`RTCSessionDescription(sdp, 'offer'|'answer')` and
`RTCIceCandidate(candidate, sdpMid, sdpMLineIndex)`.

## Error codes

| Code | Meaning |
| --- | --- |
| `invalid_pin` | Wrong PIN |
| `locked` | Too many wrong PINs; `retryAfterMs` says when to try again |
| `unsupported_version` | Different protocol version |
| `protocol_error` | Malformed or unexpected message, or frame over 64 KB |
| `timeout` | No valid `hello` within 10 s |
| `replaced` | Another monitor connected and took over |
| `not_paired` | Proof from a monitor the camera does not know (it was forgotten) |
| `invalid_proof` | The proof does not match the stored secret |

The client also raises `unreachable` and `timeout` locally for network
failures, and `wrong_camera` when the challenge carries another camera id than
the one it paired with, or the camera's proof is wrong.

## Rules

- **PIN**: 6 digits from `Random.secure()`, compared in constant time.
- **Brute force**: after 5 wrong PINs in a row every attempt is refused for
  30 s; each new lock doubles, up to 15 min. A right PIN resets it. The counter
  is global, not per IP. A wrong PIN always closes the socket.
- **Proofs**: a wrong proof is refused but does not count towards the PIN
  lock, so an old monitor retrying cannot block a new pairing. Guessing a
  256-bit secret is not practical.
- **Forgetting**: each side forgets on its own. A monitor the camera forgot
  gets `not_paired` and drops the pairing; a camera the monitor forgot just
  keeps an unused entry until it is forgotten there too.
- **One monitor (v1)**: a monitor that authenticates replaces the current one,
  so a monitor whose old socket silently died can always reconnect.
- **Liveness**: both sides send WebSocket pings every 5 s. A missing pong
  closes the socket and is reported as `connectionLost`, which the monitor must
  show as "Conexão perdida". `bye` and `closedLocally` are deliberate.
- **Limits**: at most 4 connections waiting to authenticate; extra ones get
  HTTP 503. Plain HTTP requests get 400.
- The signaling socket is not encrypted (plain `ws://` on the local network).
  It carries the PIN, SDP and, **once, at pairing time**, the pairing secret.
  Someone capturing the Wi-Fi traffic at that exact moment could learn the
  secret; later connections only carry HMAC proofs. The media itself is
  encrypted by DTLS-SRTP. A key exchange (e.g. X25519) at pairing time would
  close this gap if it ever matters.

## Data channel

Once WebRTC connects, the camera's data channel (`lullcam`, ordered) carries
small JSON messages (`lib/core/webrtc/channel_message.dart`). Unknown types
are ignored, so either side can add messages later.

| Message | Direction | When |
| --- | --- | --- |
| `{"type":"ping","seq":n}` | monitor → camera | every 2 s |
| `{"type":"pong","seq":n}` | camera → monitor | right after each ping |
| `{"type":"sound_config","threshold":x,"minDurationMs":n,"cooldownMs":n}` | monitor → camera | when the channel opens and when the parent changes the settings |
| `{"type":"level","level":x}` | camera → monitor | twice a second, loudest level since the last one (live meter in the settings) |
| `{"type":"sound","level":x}` | camera → monitor | the microphone stayed above the threshold for `minDurationMs` (at most once per `cooldownMs`) |

- **Heartbeat** (`Heartbeat`): if no pong arrives for 6 s, the monitor ends
  the session as `connectionLost`, shows "Conexão perdida", rings the alarm
  (repeating every 30 s until connected again or silenced) and reconnects.
  This catches a camera that vanished without a word much faster than WebRTC
  or the WebSocket pings. A data channel that does not open within 12 s
  (stuck ICE) counts as lost too, and the "Conexão perdida" screen stays up
  while reconnecting.
- **Sound** (`SoundSampler` + `SoundDetector`): the camera reads WebRTC's
  `media-source` audio stats every 250 ms and uses the average level since the
  last reading, `sqrt(ΔtotalAudioEnergy / ΔtotalSamplesDuration)` (falling
  back to `audioLevel`). Levels are linear, 0.0 to 1.0. Detection only runs
  while a monitor is connected, which is the only time someone can be alerted.

## Discovery (mDNS)

The camera announces `_lullcam._tcp` with its name (e.g. "Quarto do bebê") and
a TXT record: `id` (camera id), `v` (protocol version) and `ip` (its IPv4
address, for platforms that do not report resolved addresses). The camera also
tries to reuse the port from last time, so a paired monitor can find it at
the saved address even when mDNS is blocked.

The monitor connects to a paired camera at the address mDNS found for its id
or, failing that, at the last address that worked. While reconnecting, seeing
the camera appear on mDNS triggers an attempt right away.

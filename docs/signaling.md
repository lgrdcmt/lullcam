# Signaling protocol

The camera runs a WebSocket server (`lib/core/signaling/signaling_server.dart`)
and the monitor connects to it (`lib/core/signaling/signaling_client.dart`).
Every frame is a UTF-8 JSON object with a `type` field. Protocol version: **1**.

## Flow

```
Monitor                                   Camera
   | -- {"type":"hello","version":1,          |
   |     "pin":"042137","name":"iPhone"} ---> |
   | <-- {"type":"welcome","version":1,       |   PIN ok
   |      "name":"Quarto do bebê"} ---------- |
   |            or                            |
   | <-- {"type":"error","code":"invalid_pin"}|   PIN wrong, socket closed (1008)
   |                                          |
   | <-- {"type":"offer","sdp":"..."} ------- |
   | -- {"type":"answer","sdp":"..."} ------> |
   | <-> {"type":"candidate","candidate":"...",
   |      "sdpMid":"0","sdpMLineIndex":0} <-> |
   |                                          |
   | <-> {"type":"bye"} (closing on purpose)  |
```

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
| `replaced` | Another monitor paired and took over |

The client also raises `unreachable` and `timeout` locally for network failures.

## Rules

- **PIN**: 6 digits from `Random.secure()`, compared in constant time.
- **Brute force**: after 5 wrong PINs in a row every attempt is refused for
  30 s; each new lock doubles, up to 15 min. A right PIN resets it. The counter
  is global, not per IP. A wrong PIN always closes the socket.
- **One monitor (v1)**: a monitor with the right PIN replaces the current one,
  so a monitor whose old socket silently died can always reconnect.
- **Liveness**: both sides send WebSocket pings every 5 s. A missing pong
  closes the socket and is reported as `connectionLost`, which the monitor must
  show as "Conexão perdida". `bye` and `closedLocally` are deliberate.
- **Limits**: at most 4 connections waiting to authenticate; extra ones get
  HTTP 503. Plain HTTP requests get 400.
- The signaling socket is not encrypted (plain `ws://` on the local network).
  It carries only the PIN and SDP; the media itself is encrypted by DTLS-SRTP.

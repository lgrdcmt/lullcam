import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var monitorBackground: MonitorBackground?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MonitorBackground") {
      monitorBackground = MonitorBackground(messenger: registrar.messenger())
    }
  }
}

/// The class method of flutter_webrtc's `FlutterWebRTCPlugin` that turns its
/// audio session handling on and off. Called through the Objective-C runtime,
/// so the app needs no build dependency on the plugin's headers.
@objc private protocol WebRTCAudioSessionManagement {
  func setAudioSessionManagementEnabled(_ enabled: Bool)
}

private func setWebRTCAudioSessionManagement(_ enabled: Bool) {
  guard let plugin = NSClassFromString("FlutterWebRTCPlugin") else {
    NSLog("MonitorBackground: FlutterWebRTCPlugin not found")
    return
  }
  (plugin as AnyObject).setAudioSessionManagementEnabled?(enabled)
}

/// Keeps the monitor listening with the screen locked (Dart side:
/// `lib/features/monitor/monitor_background.dart`).
///
/// iOS keeps an app with the `audio` background mode running only while it
/// plays audio. The baby's audio does that while connected, but not after the
/// connection drops, and then the "Conexão perdida" alarm and the reconnection
/// would stop with the app suspended. So, while the monitor is on:
///
/// - The audio session stays active, in the category WebRTC expects
///   (`playAndRecord`, which also plays with the silent switch on and with
///   the screen locked; the microphone is not used, since the monitor sends
///   no audio), with `defaultToSpeaker` so the alerts come out loud instead
///   of on the earpiece, and `mixWithOthers` so the parents can listen to
///   something else without that app interrupting the baby's audio. Before,
///   the session was deactivated when the connection dropped, so the alerts
///   only vibrated.
/// - A silent loop keeps the app awake even with no WebRTC audio.
/// - flutter_webrtc stops managing the session, since it deactivates it when
///   the peer connection closes, which would stop the loop.
/// - After an interruption (a phone call) the session and the loop come back,
///   and a watchdog checks every few seconds in case a notice was missed.
final class MonitorBackground: NSObject {
  private let channel: FlutterMethodChannel
  private var player: AVAudioPlayer?
  private var watchdog: Timer?
  private var active = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "io.github.lgrdcmt.lullcam/monitor_background",
      binaryMessenger: messenger
    )
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      switch call.method {
      case "start":
        result(self.start())
      case "stop":
        self.stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let center = NotificationCenter.default
    center.addObserver(
      self,
      selector: #selector(onInterruption(_:)),
      name: AVAudioSession.interruptionNotification,
      object: nil
    )
    center.addObserver(
      self,
      selector: #selector(onMediaServicesReset),
      name: AVAudioSession.mediaServicesWereResetNotification,
      object: nil
    )
  }

  /// Returns a FlutterError if the audio session could not be set up.
  private func start() -> Any? {
    active = true
    setWebRTCAudioSessionManagement(false)
    watchdog?.invalidate()
    watchdog = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
      try? self?.resume()
    }
    do {
      try resume()
      return nil
    } catch {
      return FlutterError(
        code: "audioSession",
        message: error.localizedDescription,
        details: nil
      )
    }
  }

  private func stop() {
    active = false
    watchdog?.invalidate()
    watchdog = nil
    player?.stop()
    player = nil
    setWebRTCAudioSessionManagement(true)
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  /// Sets up the session and the silent loop, if they are not already.
  private func resume() throws {
    guard active else { return }
    let session = AVAudioSession.sharedInstance()
    let options: AVAudioSession.CategoryOptions = [
      .mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP,
    ]
    if session.category != .playAndRecord || session.mode != .default
      || !session.categoryOptions.isSuperset(of: options)
    {
      try session.setCategory(.playAndRecord, mode: .default, options: options)
    }
    try session.setActive(true)
    if player == nil {
      let loop = try AVAudioPlayer(data: MonitorBackground.silence)
      loop.numberOfLoops = -1
      loop.prepareToPlay()
      player = loop
    }
    if player?.isPlaying != true {
      player?.play()
    }
  }

  @objc private func onInterruption(_ notification: Notification) {
    guard
      let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
      AVAudioSession.InterruptionType(rawValue: raw) == .ended
    else { return }
    try? resume()
  }

  @objc private func onMediaServicesReset() {
    // Every audio object is invalid after a reset.
    player = nil
    try? resume()
  }

  /// One second of silence: a 16-bit mono PCM WAV at 8 kHz.
  private static let silence: Data = {
    let sampleRate: UInt32 = 8000
    let dataSize: UInt32 = sampleRate * 2
    var wav = Data()
    func append<T: FixedWidthInteger>(_ value: T) {
      withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) }
    }
    wav.append(contentsOf: Array("RIFF".utf8))
    append(UInt32(36) + dataSize)
    wav.append(contentsOf: Array("WAVE".utf8))
    wav.append(contentsOf: Array("fmt ".utf8))
    append(UInt32(16))  // fmt chunk size
    append(UInt16(1))  // PCM
    append(UInt16(1))  // mono
    append(sampleRate)
    append(sampleRate * 2)  // byte rate
    append(UInt16(2))  // block align
    append(UInt16(16))  // bits per sample
    wav.append(contentsOf: Array("data".utf8))
    append(dataSize)
    wav.append(Data(count: Int(dataSize)))
    return wav
  }()
}

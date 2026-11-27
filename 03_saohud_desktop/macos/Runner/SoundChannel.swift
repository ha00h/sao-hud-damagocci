import Cocoa
import FlutterMacOS

/// `saohud/sound`: 짧은 UI 효과음 재생. 모든 창(엔진)이 같은 소리 캐시와 음소거 설정을 공유한다.
enum SoundChannel {
  private static let mutedKey = "saohud.soundMuted"
  private static var sounds: [String: NSSound] = [:]

  static func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "saohud/sound", binaryMessenger: messenger)
      .setMethodCallHandler(handle)
  }

  private static var muted: Bool {
    get { UserDefaults.standard.bool(forKey: mutedKey) }
    set { UserDefaults.standard.set(newValue, forKey: mutedKey) }
  }

  private static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "isLoaded":
      result(sounds[args?["name"] as? String ?? ""] != nil)
    case "load":
      guard let name = args?["name"] as? String,
        let data = (args?["data"] as? FlutterStandardTypedData)?.data,
        let sound = NSSound(data: data)
      else {
        result(FlutterError(code: "BAD_SOUND", message: "Cannot decode sound", details: nil))
        return
      }
      sounds[name] = sound
      result(nil)
    case "play":
      if !muted, let name = args?["name"] as? String, let sound = sounds[name] {
        sound.stop()
        sound.play()
      }
      result(nil)
    case "isMuted":
      result(muted)
    case "setMuted":
      muted = args?["muted"] as? Bool ?? false
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

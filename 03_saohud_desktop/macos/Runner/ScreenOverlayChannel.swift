import Cocoa
import FlutterMacOS

/// `saohud/screens`: the away screen covers the HUD window's monitor in Flutter,
/// and every other monitor with a plain dimming window created here.
///
/// Frames use window_manager's coordinate space: origin at the primary screen's
/// top-left, y growing downward.
final class ScreenOverlayChannel {
  private let channel: FlutterMethodChannel
  private weak var window: NSWindow?
  private var dimmers: [NSWindow] = []

  init(window: NSWindow, messenger: FlutterBinaryMessenger) {
    self.window = window
    channel = FlutterMethodChannel(name: "saohud/screens", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "currentScreenFrame":
      guard let screen = window?.screen ?? NSScreen.main else {
        result(FlutterError(code: "NO_SCREEN", message: "No screen available", details: nil))
        return
      }
      result(Self.topLeftFrame(screen.frame))
    case "showDimmers":
      showDimmers(alpha: (call.arguments as? [String: Any])?["alpha"] as? Double ?? 0.6)
      result(nil)
    case "hideDimmers":
      hideDimmers()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func showDimmers(alpha: Double) {
    hideDimmers()
    let hudScreen = window?.screen
    for screen in NSScreen.screens where screen != hudScreen {
      let dimmer = NSWindow(
        contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
      dimmer.isReleasedWhenClosed = false
      dimmer.isOpaque = false
      dimmer.hasShadow = false
      dimmer.backgroundColor = NSColor.black.withAlphaComponent(alpha)
      dimmer.level = .floating
      dimmer.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
      dimmer.setFrame(screen.frame, display: true)
      dimmer.orderFront(nil)
      dimmers.append(dimmer)
    }
  }

  private func hideDimmers() {
    dimmers.forEach { $0.orderOut(nil) }
    dimmers.removeAll()
  }

  private static func topLeftFrame(_ frame: NSRect) -> [String: Double] {
    let primaryHeight = NSScreen.screens.first?.frame.height ?? frame.height
    return [
      "x": Double(frame.origin.x),
      "y": Double(primaryHeight - frame.origin.y - frame.height),
      "width": Double(frame.width),
      "height": Double(frame.height),
    ]
  }
}

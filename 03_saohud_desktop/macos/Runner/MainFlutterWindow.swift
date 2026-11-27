import Cocoa
import FlutterMacOS
import desktop_multi_window

class MainFlutterWindow: NSWindow {
  // Borderless windows refuse key status by default; the login form needs keyboard input.
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }

  private var screenOverlayChannel: ScreenOverlayChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    HudWindowStyle.apply(to: self, controller: flutterViewController)
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    screenOverlayChannel = ScreenOverlayChannel(
      window: self, messenger: flutterViewController.engine.binaryMessenger)
    SoundChannel.register(messenger: flutterViewController.engine.binaryMessenger)

    FlutterMultiWindowPlugin.setOnWindowCreatedCallback { controller in
      RegisterGeneratedPlugins(registry: controller)
      SoundChannel.register(messenger: controller.engine.binaryMessenger)
      if let window = controller.view.window {
        HudWindowStyle.apply(to: window, controller: controller)
      }
    }

    super.awakeFromNib()
  }
}

/// Transparent, frameless, always-on-top HUD window.
enum HudWindowStyle {
  static func apply(to window: NSWindow, controller: FlutterViewController) {
    controller.backgroundColor = .clear
    // 테두리 없는 보조 창은 키 창이 되지 않으므로, 기본값(키 창에서만)이면 마우스 오버가 오지 않는다.
    controller.mouseTrackingMode = .always
    window.styleMask = [.borderless]
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.level = .floating
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
  }
}

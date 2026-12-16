// Standalone macOS app for on-device tests. No IPC with QuanPaste, no timer
// moving the page. Only AppKit's NSScrollView processes the wheel events.
import AppKit

func record(_ line: String) {
  FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

final class TargetWindow: NSWindow {
  override var canBecomeKey: Bool { true }
}

final class WheelView: NSScrollView {
  var stalls = CommandLine.arguments.contains("--stall") ? 3 : 0
  override func scrollWheel(with event: NSEvent) {
    let delta = Int(event.scrollingDeltaY.rounded())
    let blocked = stalls > 0
    if blocked { stalls -= 1 } else { super.scrollWheel(with: event) }
    record("wheel window=\(event.windowNumber) dy=\(delta) blocked=\(blocked)")
  }
}

final class Page: NSView {
  override var isFlipped: Bool { true }
  override var isOpaque: Bool { true }
  override func draw(_ dirtyRect: NSRect) {
    NSColor.white.setFill()
    bounds.fill()
    for i in 0..<40 {
      let y = CGFloat(i * 40)
      NSColor(
        srgbRed: CGFloat(i * 73 % 181) / 255, green: CGFloat(i * 17 % 172) / 255,
        blue: 0.74, alpha: 1
      ).setFill()
      CGRect(x: 12, y: y + 4, width: 23, height: 32).fill()
      CGRect(x: 340, y: y + 10, width: 20 + CGFloat(i * 53 % 211), height: 20).fill()
      let label = String(format: "Row %02d    QP %04d", i + 1, 8355 + i * 17)
      label.draw(
        at: CGPoint(x: 52, y: y + 6),
        withAttributes: [
          .font: NSFont.monospacedSystemFont(ofSize: 21, weight: .medium),
          .foregroundColor: NSColor.black,
        ])
    }
  }
}

let application = NSApplication.shared
application.setActivationPolicy(.regular)
let screen = NSScreen.screens[0]
let area = screen.visibleFrame
let rect = CGRect(x: area.minX + 28, y: area.maxY - 496, width: 620, height: 472)
let window = TargetWindow(
  contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
window.isReleasedWhenClosed = false
window.hasShadow = false
window.title = "QP native scroll test"
window.backgroundColor = NSColor(srgbRed: 0.09, green: 0.18, blue: 0.29, alpha: 1)
let view = WheelView(frame: CGRect(x: 0, y: 28, width: 620, height: 400))
view.automaticallyAdjustsContentInsets = false
view.verticalScrollElasticity = .none
view.horizontalScrollElasticity = .none
view.borderType = .noBorder
let page = Page(frame: CGRect(x: 0, y: 0, width: 620, height: 1600))
view.documentView = page
window.contentView!.addSubview(view)
@MainActor func label(_ text: String, frame: CGRect) {
  let field = NSTextField(labelWithString: text)
  field.frame = frame
  field.font = NSFont.monospacedSystemFont(ofSize: 16, weight: .medium)
  field.textColor = .white
  window.contentView!.addSubview(field)
}
label("QuanPaste 8355    Native scroll test", frame: CGRect(x: 16, y: 434, width: 420, height: 26))
label("Stationary footer", frame: CGRect(x: 16, y: 1, width: 520, height: 22))
let reset = NSButton(title: "Top", target: nil, action: nil)
reset.frame = CGRect(x: 504, y: 434, width: 96, height: 32)
@MainActor final class Reset: NSObject {
  @objc func run() { page.scroll(.zero) }
}
let handle = Reset()
reset.target = handle
reset.action = #selector(Reset.run)
window.contentView!.addSubview(reset)
view.contentView.postsBoundsChangedNotifications = true
let observer = NotificationCenter.default.addObserver(
  forName: NSView.boundsDidChangeNotification, object: view.contentView, queue: .main
) { _ in MainActor.assumeIsolated { record("position=\(view.documentVisibleRect.minY)") } }
window.makeKeyAndOrderFront(nil)
@MainActor func addBar(_ offset: CGFloat, _ height: CGFloat) {
  let toolbar = NSWindow(
    contentRect: CGRect(x: rect.minX, y: rect.maxY + offset, width: rect.width, height: height),
    styleMask: .borderless, backing: .buffered, defer: false)
  toolbar.hasShadow = false
  toolbar.backgroundColor = .darkGray
  window.addChildWindow(toolbar, ordered: .above)
  toolbar.orderFrontRegardless()
}
// Reproduce full-screen window arrangements without changing Spaces.
if CommandLine.arguments.contains("--toolbar") {
  addBar(-28, 28)
} else if CommandLine.arguments.contains("--split") {
  addBar(-6, 26)
  addBar(0, 10)
  addBar(10, 10)
}
let factor = screen.backingScaleFactor
let pixels = CGRect(
  x: rect.minX, y: screen.frame.maxY - rect.maxY, width: rect.width,
  height: rect.height
).applying(CGAffineTransform(scaleX: factor, y: factor))
// Do not let the driver send input until this exact window is ready.
@MainActor func signalWhenActive(_ remaining: Int) {
  let front = NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid()
  if application.isActive && window.isKeyWindow && window.isVisible && front {
    record(
      "ready pid=\(getpid()) window=\(window.windowNumber) select=\(pixels) scale=\(factor) stalls=\(view.stalls)"
    )
  } else if remaining > 0 {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      MainActor.assumeIsolated { signalWhenActive(remaining - 1) }
    }
  } else {
    record("not ready: active=\(application.isActive) key=\(window.isKeyWindow) front=\(front)")
    NSApp.terminate(nil)
  }
}
// A main-queue block can run before AppKit finishes launching. Request focus
// once after launch, never after the test deliberately switches applications.
@MainActor final class ReceiverDelegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.activate(ignoringOtherApps: true)
    signalWhenActive(80)
  }
}
let receiverDelegate = ReceiverDelegate()
application.delegate = receiverDelegate
DispatchQueue.main.asyncAfter(deadline: .now() + 600) {
  MainActor.assumeIsolated { NSApp.terminate(nil) }
}
withExtendedLifetime(receiverDelegate) { application.run() }

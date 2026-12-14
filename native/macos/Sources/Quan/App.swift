import AppKit
import Carbon
import ScreenCaptureKit
import ServiceManagement

let zh = Locale.preferredLanguages.first?.hasPrefix("zh") == true
func tr(_ cn: String, _ en: String) -> String { zh ? cn : en }
let defaults = UserDefaults.standard
let app = Agent()
func alert(_ message: String) {
  let a = NSAlert()
  a.messageText = "QuanPaste"
  a.informativeText = message
  a.window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
  NSApp.activate(ignoringOtherApps: true)
  a.runModal()
}
func item(_ title: String, _ target: AnyObject, _ action: Selector, _ tag: Int = 0) -> NSMenuItem {
  let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
  i.target = target
  i.tag = tag
  return i
}
class Panel: NSPanel {
  override var canBecomeKey: Bool { true }
  init(_ frame: NSRect) {
    super.init(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    level = .floating
  }
}
class Agent: NSObject {
  var status: NSStatusItem!
  var panels = [Panel]()
  var pins = [Panel]()
  var keys = [EventHotKeyRef]()
  var busy = false
  let windowsUI = Windows()
  var windows = [(CGRect, pid_t)]()
  func start() {
    NSApp.setActivationPolicy(.accessory)
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    status.button?.toolTip = "QuanPaste"
    let m = NSMenu()
    let names =
      zh
      ? ["截图", "贴图", "隐藏 / 显示", "取色", "历史记录", "设置", "恢复鼠标交互", "退出"]
      : [
        "Capture", "Pin clipboard", "Toggle pins", "Pick color", "History", "Settings",
        "Restore mouse input", "Quit",
      ]
    for (i, n) in names.enumerated() {
      if [4, 7].contains(i) { m.addItem(.separator()) }
      m.addItem(item(n, self, #selector(run(_:)), i))
    }
    status.menu = m
    status.button?.image = MenuGlyph.image
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, e, _ in
        var id = EventHotKeyID()
        GetEventParameter(
          e, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID), nil,
          MemoryLayout.size(ofValue: id), nil, &id)
        DispatchQueue.main.async { app.action(Int(id.id)) }
        return noErr
      }, 1, &spec, nil, nil)
    bind()
  }
  func bind() {
    keys.forEach { UnregisterEventHotKey($0) }
    keys = []
    let codes = [
      0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6,
      122, 99,
    ]
    let names = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init) + ["F1", "F3"]
    for (i, k) in (defaults.stringArray(forKey: "keys") ?? ["A", "S", "H", "C", "R"]).prefix(5)
      .enumerated()
    {
      guard let index = names.firstIndex(of: k) else { continue }
      var ref: EventHotKeyRef?
      let ok = RegisterEventHotKey(
        UInt32(codes[index]), index >= 26 ? 0 : UInt32(optionKey),
        EventHotKeyID(signature: 0x5150_4153, id: UInt32(i)), GetApplicationEventTarget(), 0, &ref)
      status.menu?.item(at: i)?.title =
        (zh
        ? ["截图", "贴图", "隐藏 / 显示", "取色", "历史记录"] : ["Capture", "Pin", "Toggle", "Color", "History"])[
          i] + "    " + (ok == noErr ? (index >= 26 ? k : "⌥" + k) : "⚠ " + k)
      if let ref { keys.append(ref) }
    }
  }
  @objc func run(_ sender: NSMenuItem) { action(sender.tag) }
  func action(_ n: Int) {
    if n == 7 {
      NSApp.terminate(nil)
      return
    }
    guard !busy && panels.isEmpty else { return }
    switch n {
    case 0, 3:
      busy = true
      Task { @MainActor in await capture(n == 3) }
    case 1:
      let pb = NSPasteboard.general
      if let file = NSURL(from: pb), file.isFileURL, file.pathExtension?.lowercased() == "webp",
        let img = try? Codec.read(file as URL)
      {
        pin(NSImage(cgImage: img, size: .zero))
      } else if let image = NSImage(pasteboard: pb) {
        pin(image)
      } else if let url = NSURL(from: pb), url.isFileURL,
        let image = NSImage(contentsOf: url as URL)
      {
        pin(image)
      } else if let s = pb.string(forType: .string) {
        let label = NSTextField(wrappingLabelWithString: s)
        label.font = .systemFont(ofSize: 18)
        label.frame.size.width = 360
        let size = NSSize(
          width: 400,
          height: min(
            1200,
            label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: 360, height: 10000)).height
              + 40))
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.textBackgroundColor.setFill()
        NSRect(origin: .zero, size: size).fill()
        label.frame = NSRect(origin: .zero, size: size).insetBy(dx: 20, dy: 20)
        label.draw(label.bounds)
        if s.count == 7, s.first == "#", let c = Int(s.dropFirst(), radix: 16) {
          NSColor(
            srgbRed: CGFloat(c >> 16) / 255, green: CGFloat(c >> 8 & 255) / 255,
            blue: CGFloat(c & 255) / 255, alpha: 1
          ).setFill()
          NSRect(x: 270, y: 8, width: 110, height: size.height - 16).fill()
        }
        image.unlockFocus()
        pin(image)
      }
    case 2:
      let hide = pins.contains { $0.isVisible }
      pins.forEach { if hide { $0.orderOut(nil) } else { $0.orderFrontRegardless() } }
    case 4: windowsUI.open(true)
    case 5: windowsUI.open(false)
    case 6: pins.forEach { $0.ignoresMouseEvents = false }
    default: break
    }
  }
  func pin(_ image: NSImage) {
    let screen =
      NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!
    let scale = min(
      1, screen.visibleFrame.width / image.size.width,
      screen.visibleFrame.height / image.size.height)
    let p = Panel(
      NSRect(
        origin: .zero,
        size: NSSize(width: image.size.width * scale, height: image.size.height * scale)))
    p.setFrameOrigin(
      NSPoint(x: screen.frame.midX - p.frame.width / 2, y: screen.frame.midY - p.frame.height / 2))
    p.contentView = Pin(image)
    pins.append(p)
    p.orderFrontRegardless()
  }
  func end() {
    for panel in panels {
      panel.close()
      panel.contentView = nil
    }
    windows.removeAll()
    panels = []
    busy = false
  }
  @MainActor func capture(_ color: Bool, measuring: Bool = false) async {
    defer { busy = false }
    guard CGPreflightScreenCaptureAccess() || (!measuring && CGRequestScreenCaptureAccess()) else {
      if measuring { return }
      PrivacyPane.screen.prompt()
      return
    }
    do {
      let content = try await SCShareableContent.excludingDesktopWindows(
        false, onScreenWindowsOnly: true)
      windows = content.windows.compactMap { w in
        guard w.windowLayer == 0, let pid = w.owningApplication?.processID, pid != getpid() else {
          return nil
        }
        return (w.frame, pid)
      }
      for screen in NSScreen.screens {
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! UInt32
        guard let d = content.displays.first(where: { $0.displayID == id }) else { continue }
        let f = SCContentFilter(
          display: d,
          excludingApplications: content.applications.filter { $0.processID == getpid() },
          exceptingWindows: [])
        let c = SCStreamConfiguration()
        c.width = Int(screen.frame.width * screen.backingScaleFactor)
        c.height = Int(screen.frame.height * screen.backingScaleFactor)
        c.showsCursor = false
        c.colorSpaceName = CGColorSpace.sRGB
        let image = try await SCScreenshotManager.captureImage(contentFilter: f, configuration: c)
        let p = Panel(screen.frame)
        p.level = .screenSaver
        p.acceptsMouseMovedEvents = true
        p.contentView = Editor(image, screen.frame, color)
        panels.append(p)
      }
      if measuring { return }
      panels.forEach { $0.orderFrontRegardless() }
      panels.first { $0.frame.contains(NSEvent.mouseLocation) }?.makeKey()
    } catch {
      end()
      if measuring { return }
      if (error as NSError).domain == SCStreamErrorDomain
        && (error as NSError).code == SCStreamError.Code.userDeclined.rawValue
      {
        PrivacyPane.screen.prompt()
      } else {
        alert(error.localizedDescription)
      }
    }
  }
}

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
  let pinManager = PinManager()
  var pins: [Panel] { pinManager.panels }
  let hotkeys = HotKeyManager()
  var scrolling: ScrollController?
  let captureSession = CaptureSession()
  var busy = false
  let windowsUI = Windows()
  var windows = [(CGRect, pid_t)]()
  @MainActor func start() {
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
    m.insertItem(captureMenu(), at: 1)
    let groups = m.group(tr("贴图分组", "Pin groups"))
    groups.delegate = pinManager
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
        app.hotkeys.pressed(id.id)
        return noErr
      }, 1, &spec, nil, nil)
    hotkeys.start()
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
      pinManager.toggleVisibility(pinManager.items)
    case 4: windowsUI.open(true)
    case 5: windowsUI.open(false)
    case 6: pins.forEach { $0.ignoresMouseEvents = false }
    default: break
    }
  }
  func pin(_ image: NSImage, at origin: CGPoint? = nil) {
    let screen =
      NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!
    let scale: CGFloat =
      origin != nil
      ? 1
      : min(
        1, screen.visibleFrame.width / image.size.width,
        screen.visibleFrame.height / image.size.height)
    let p = Panel(
      NSRect(
        origin: .zero,
        size: NSSize(width: image.size.width * scale, height: image.size.height * scale)))
    p.setFrameOrigin(
      origin
        ?? NSPoint(
          x: screen.frame.midX - p.frame.width / 2, y: screen.frame.midY - p.frame.height / 2))
    p.isOpaque = false
    p.backgroundColor = .clear
    p.contentView = Pin(image)
    pinManager.exitSolo()
    pinManager.panels.append(p)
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
  @MainActor func capture(
    _ color: Bool, measuring: Bool = false, start: CaptureSession.Start = .normal
  ) async {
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
      let mode = Editor.ColorMode()
      var target: Panel?
      let previous = CaptureRegion.load()
      let mainTop = NSScreen.screens.first?.frame.maxY ?? 0
      var activeRect: CGRect?
      if case .active(let pid) = start, let r = windows.first(where: { $0.1 == pid })?.0 {
        activeRect = CGRect(x: r.minX, y: mainTop - r.maxY, width: r.width, height: r.height)
      }
      let activeDisplay = NSScreen.screens.max { a, b in
        func area(_ frame: CGRect) -> CGFloat {
          let overlap = (activeRect ?? .null).intersection(frame)
          return overlap.width * overlap.height
        }
        return area(a.frame) < area(b.frame)
      }
      for screen in NSScreen.screens {
        guard content.displays.contains(where: { $0.displayID == screen.displayID }) else {
          continue
        }
        let image = try await CaptureSession.image(
          screen, content: content, cursor: !color && defaults.bool(forKey: "includeCursor"))
        let p = Panel(screen.frame)
        p.level = .screenSaver
        p.acceptsMouseMovedEvents = true
        let editor = Editor(image, screen.frame, color, mode: mode)
        editor.displayID = screen.displayID
        switch start {
        case .normal: break
        case .previous:
          editor.selection = previous?.restored(
            on: screen.displayID, scale: editor.scale, in: editor.full)
        case .sized(let size):
          if screen.frame.contains(NSEvent.mouseLocation) {
            editor.selection = CaptureRegion.constrained(
              CGRect(
                x: (editor.full.width - size.width) / 2, y: (editor.full.height - size.height) / 2,
                width: size.width, height: size.height
              ).integral, aspect: nil, in: editor.full)
          }
        case .active:
          if let activeRect, activeDisplay == screen {
            let r = activeRect.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY).applying(
              CGAffineTransform(scaleX: editor.scale, y: editor.scale)
            ).integral.intersection(editor.full)
            if !r.isEmpty { editor.selection = r }
          }
        }
        if editor.selection != nil { target = p }
        p.contentView = editor
        panels.append(p)
      }
      if measuring { return }
      if let target {
        target.orderFrontRegardless()
        target.makeKey()
        return
      }
      guard !panels.isEmpty else { throw CocoaError(.fileReadUnknown) }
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

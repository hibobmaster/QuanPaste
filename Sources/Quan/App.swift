import AppKit
import Carbon
import ScreenCaptureKit
import ServiceManagement

let defaults = VerificationScope.current?.preferences ?? UserDefaults.standard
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
  var channel: LocalChannel?
  var interactive: InteractiveRequest?
  var ocrTask: Task<Void, Never>?
  var status: NSStatusItem!
  var statusMenu: NSMenu?
  var panels = [Panel]()
  let pinManager = PinManager()
  var pins: [Panel] { pinManager.panels }
  let hotkeys = HotKeyManager()
  var scrolling: ScrollController?
  let corners = CornerMonitor()
  let superCapture = SuperCapture()
  var pendingQuery: String?
  var afterSelection: ShortcutAction?
  let captureSession = CaptureSession()
  var busy = false
  let windowsUI = Windows()
  var windows = [ScrollTarget]()
  var detectedWindows = [DetectedWindow]()
  @MainActor func start() {
    NSApp.setActivationPolicy(.accessory)
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    status.button?.toolTip = "QuanPaste"
    rebuildStatusMenu()
    status.button?.target = self
    status.button?.action = #selector(statusClick(_:))
    status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp, .otherMouseUp])
    status.button?.image = MenuGlyph.image
    if let button = status.button {
      let drop = PinDrop(frame: button.bounds)
      drop.alternateClick = { [weak self, weak button] event in
        if let button { self?.statusClick(button, event: event) }
      }
      button.addSubview(drop)
    }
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
    corners.install()
    superCapture.install()
  }
  @MainActor func rebuildStatusMenu() {
    let m = NSMenu()
    let names = [
      tr("截图", "截圖", "Capture"),
      tr("贴图", "貼圖", "Pin clipboard"),
      tr("隐藏 / 显示", "隱藏 / 顯示", "Toggle pins"),
      tr("取色", "取色", "Pick color"),
      tr("历史记录", "歷史記錄", "History"),
      tr("设置", "設定", "Settings"),
      tr("恢复鼠标交互", "恢復滑鼠互動", "Restore mouse input"),
      tr("退出", "結束", "Quit"),
    ]
    for (i, n) in names.enumerated() {
      if i == 4 { m.group(tr("贴图分组", "貼圖分組", "Pin groups")).delegate = pinManager }
      if [4, 7].contains(i) { m.addItem(.separator()) }
      m.addItem(item(n, self, #selector(run(_:)), i))
    }
    m.insertItem(captureMenu(), at: 1)
    statusMenu = m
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
      Task { @MainActor in
        captureSession.cancel(status)
        await capture(n == 3)
      }
    case 1:
      pinInput(actionPasteboard)
    case 2:
      pinManager.toggleVisibility(pinManager.items)
    case 4: windowsUI.open(true)
    case 5: windowsUI.open(false)
    case 6:
      pins.forEach {
        $0.ignoresMouseEvents = false
        ($0.contentView as? Pin)?.locked = false
      }
      pinManager.changed()
    default: break
    }
  }
  @discardableResult func pin(
    _ image: NSImage, at origin: CGPoint? = nil, id: UUID = UUID(), show: Bool = true
  ) -> Pin {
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
    let pin = Pin(image, id: id)
    p.contentView = pin
    pinManager.exitSolo()
    pinManager.panels.append(p)
    if show { p.orderFrontRegardless() }
    pinManager.changed()
    return pin
  }
  func end(preserveRequest: Bool = false) {
    if Thread.isMainThread {
      MainActor.assumeIsolated {
        ToolbarCustomizerPanel.shared.close()
        StyleColorPanelController.shared.close()
      }
    } else {
      DispatchQueue.main.async {
        ToolbarCustomizerPanel.shared.close()
        StyleColorPanelController.shared.close()
      }
    }
    ocrTask?.cancel()
    ocrTask = nil
    if !preserveRequest { complete(CommandReply(error: CommandFailure.cancelled)) }
    afterSelection = nil
    for panel in panels {
      panel.close()
      panel.contentView = nil
    }
    windows.removeAll()
    detectedWindows.removeAll()
    panels = []
    busy = false
  }
  @MainActor func capture(
    _ color: Bool, measuring: Bool = false, start: CaptureSession.Start = .normal,
    recipe: CaptureRecipe? = nil
  ) async {
    var ready: Editor?
    defer {
      busy = false
      ready?.runRecipe()
      if panels.isEmpty { afterSelection = nil }
    }
    var foreground: CGRect?
    if case .active(let pid) = start {
      foreground =
        ScrollTarget.activeWindow(for: pid, windows: ScrollTarget.ordered()) {
          AXUIElement.focusedFrame(for: pid)
        }?.bounds
    }
    guard CGPreflightScreenCaptureAccess() || (!measuring && CGRequestScreenCaptureAccess()) else {
      if measuring { return }
      PrivacyPane.screen.prompt()
      return
    }
    do {
      let content = try await SCShareableContent.excludingDesktopWindows(
        false, onScreenWindowsOnly: true)
      try Task.checkCancellation()
      // SCShareableContent.windows is not reliably ordered front to back.
      // Freeze WindowServer's ordering for AX hit tests on this screenshot.
      windows = ScrollTarget.ordered()
      detectedWindows = DetectedWindow.ordered()
      let mode = Editor.ColorMode()
      var target: Panel?
      let previous = CaptureRegion.load()
      let mainTop = NSScreen.screens.first?.frame.maxY ?? 0
      var activeRect: CGRect?
      if case .active(let pid) = start,
        let r = foreground ?? windows.first(where: { $0.pid == pid })?.bounds
      {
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
        if case .drag(let drag) = start, screen.displayID != drag.display { continue }
        guard content.displays.contains(where: { $0.displayID == screen.displayID }) else {
          continue
        }
        let image = try await CaptureSession.image(
          screen, content: content, cursor: !color && defaults.bool(forKey: "includeCursor"))
        try Task.checkCancellation()
        let p = Panel(screen.frame)
        p.level = .screenSaver
        p.acceptsMouseMovedEvents = true
        let editor = Editor(image, screen.frame, color, mode: mode)
        editor.displayID = screen.displayID
        editor.recipe = recipe
        switch start {
        case .normal: break
        case .drag(let drag):
          guard drag.frame == screen.frame else { throw CocoaError(.userCancelled) }
          drag.present(in: editor)
        case .previous:
          editor.selection = previous?.restored(
            on: screen.displayID, scale: editor.scale, in: editor.full)
        case .sized(let size):
          if screen.frame.contains(NSEvent.mouseLocation) {
            editor.selection = CaptureRegion.centered(size, in: editor.full)
          }
        case .active:
          if let activeRect, activeDisplay == screen {
            let r = activeRect.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY).applying(
              CGAffineTransform(scaleX: editor.scale, y: editor.scale)
            ).integral.intersection(editor.full)
            if !r.isEmpty { editor.selection = r }
          }
        }
        if recipe?.source == .display && screen.frame.contains(NSEvent.mouseLocation) {
          editor.selection = editor.full
        }
        if editor.selection != nil { target = p }
        p.contentView = editor
        panels.append(p)
      }
      if measuring { return }
      if let target {
        target.orderFrontRegardless()
        target.makeKey()
        if recipe != nil { ready = target.contentView as? Editor }
        return
      }
      if let recipe, recipe.source != .region {
        // Offer manual selection if the display or requested window disappeared.
        for panel in panels {
          (panel.contentView as? Editor)?.maskInfo = tr(
            "目标不可用，请手动框选", "目標無法使用，請手動框選", "Target unavailable. Select a region manually.")
        }
      }
      guard !panels.isEmpty else { throw CocoaError(.fileReadUnknown) }
      panels.forEach { $0.orderFrontRegardless() }
      panels.first { $0.frame.contains(NSEvent.mouseLocation) }?.makeKey()
    } catch {
      if Task.isCancelled {
        end()
        return
      }
      complete(CommandReply(error: error))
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

package import AppKit
import Carbon
import OSLog
import ScreenCaptureKit
import ServiceManagement

@MainActor func alert(_ message: String) {
  let a = NSAlert()
  a.messageText = "QuanPaste"
  a.informativeText = message
  a.window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
  NSApp.activate(ignoringOtherApps: true)
  a.runModal()
}
@MainActor func item(_ title: String, _ target: AnyObject, _ action: Selector, _ tag: Int = 0) -> NSMenuItem {
  let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
  i.target = target
  i.tag = tag
  return i
}
package class Panel: NSPanel {
  override package var canBecomeKey: Bool { true }
  package init(_ frame: NSRect) {
    super.init(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    level = .floating
  }
}
@MainActor package class Agent: NSObject {
  package let environment: AppEnvironment
  package let pinManager: PinManager
  package let hotkeys: HotKeyManager
  let corners: CornerMonitor
  package let superCapture: SuperCapture
  package let windowsUI: Windows
  package init(environment: AppEnvironment = .current) {
    self.environment = environment
    self.pinManager = PinManager(environment: environment)
    self.hotkeys = HotKeyManager(environment: environment)
    self.corners = CornerMonitor(environment: environment)
    self.superCapture = SuperCapture(environment: environment)
    self.windowsUI = Windows(environment: environment)
    super.init()
  }
  package var channel: LocalChannel?
  package var interactive: InteractiveRequest?
  var ocrTask: Task<Void, Never>?
  package var status: NSStatusItem!
  package var statusMenu: NSMenu?
  package var panels = [Panel]()
  var pins: [Panel] { pinManager.panels }
  package var scrolling: ScrollController?
  var pendingQuery: String?
  package var afterSelection: ShortcutAction?
  let captureSession = CaptureSession()
  package var busy = false
  var windows = [ScrollTarget]()
  var detectedWindows = [DetectedWindow]()
  @MainActor package func start() {
    NSApp.setActivationPolicy(.accessory)
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    status.button?.toolTip = "QuanPaste"
    rebuildStatusMenu()
    status.button?.target = self
    status.button?.action = #selector(statusClick(_:))
    status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp, .otherMouseUp])
    status.button?.image = MenuGlyph.image
    if let button = status.button {
      let drop = PinDrop(frame: button.bounds, environment: environment)
      drop.alternateClick = { [weak self, weak button] event in
        if let button { self?.statusClick(button, event: event) }
      }
      button.addSubview(drop)
    }
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, e, userInfo in
        guard let userInfo else { return noErr }
        var id = EventHotKeyID()
        GetEventParameter(
          e, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID), nil,
          MemoryLayout.size(ofValue: id), nil, &id)
        let hotKeyID = id.id
        let agent = Unmanaged<Agent>.fromOpaque(userInfo).takeUnretainedValue()
        MainActor.assumeIsolated { agent.hotkeys.pressed(hotKeyID) }
        return noErr
      }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    hotkeys.start()
    corners.install()
    superCapture.install()
  }
  @MainActor func rebuildStatusMenu() {
    let m = NSMenu()
    let names = [
      tr("actions.capture"),
      tr("actions.pin_clipboard"),
      tr("menu.toggle_pins"),
      tr("actions.pick_color"),
      tr("actions.history"),
      tr("menu.settings"),
      tr("menu.restore_mouse_input"),
      tr("menu.quit"),
    ]
    for (i, n) in names.enumerated() {
      if i == 4 { m.group(tr("menu.pin_groups")).delegate = pinManager }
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
      pinInput(environment.pasteboard)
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
  package static func pinPlacement(
    imageSize: NSSize, origin: CGPoint?, screenFrame: CGRect?, visibleFrame: CGRect?
  ) -> NSRect {
    let scale: CGFloat
    if origin != nil {
      scale = 1
    } else if let visibleFrame, imageSize.width > 0, imageSize.height > 0 {
      scale = min(1, visibleFrame.width / imageSize.width, visibleFrame.height / imageSize.height)
    } else {
      scale = 1
    }
    let size = NSSize(width: imageSize.width * scale, height: imageSize.height * scale)
    let resolvedOrigin: NSPoint
    if let origin {
      resolvedOrigin = origin
    } else if let screenFrame {
      resolvedOrigin = NSPoint(
        x: screenFrame.midX - size.width / 2, y: screenFrame.midY - size.height / 2)
    } else {
      resolvedOrigin = .zero
    }
    return NSRect(origin: resolvedOrigin, size: size)
  }

  @discardableResult package func pin(
    _ image: NSImage, at origin: CGPoint? = nil, id: UUID = UUID(), show: Bool = true
  ) -> Pin {
    let screen =
      NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
      ?? NSScreen.main
      ?? NSScreen.screens.first
    if screen == nil {
      Log.pin.notice("No active NSScreen available when creating pin; falling back to default origin")
    }
    let rect = Self.pinPlacement(
      imageSize: image.size, origin: origin,
      screenFrame: screen?.frame, visibleFrame: screen?.visibleFrame)
    let p = Panel(NSRect(origin: .zero, size: rect.size))
    p.setFrameOrigin(rect.origin)
    p.isOpaque = false
    p.backgroundColor = .clear
    let pin = Pin(image, id: id, environment: environment)
    p.contentView = pin
    pinManager.exitSolo()
    pinManager.panels.append(p)
    if show { p.orderFrontRegardless() }
    pinManager.changed()
    return pin
  }
  package func end(preserveRequest: Bool = false) {
    ToolbarCustomizerPanel.shared.close()
    StyleColorPanelController.shared.close()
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
  @MainActor package func capture(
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
      Log.capture.warning("Screen capture permission denied or unavailable (measuring=\(measuring, privacy: .public))")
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
          screen, content: content,
          cursor: !color && environment.preferences.bool(forKey: "includeCursor"))
        try Task.checkCancellation()
        let p = Panel(screen.frame)
        p.level = .screenSaver
        p.acceptsMouseMovedEvents = true
        let editor = Editor(
          image, screen.frame, color, mode: mode, environment: environment)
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
          (panel.contentView as? Editor)?.maskInfo = tr("menu.target_unavailable_select_a")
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
        Log.capture.warning("Screen capture permission declined by user")
        PrivacyPane.screen.prompt()
      } else {
        Log.capture.error("Capture failed: \(error.localizedDescription, privacy: .public)")
        alert(error.localizedDescription)
      }
    }
  }
}

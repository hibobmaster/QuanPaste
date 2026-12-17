package import AppKit
import ScreenCaptureKit

extension AXUIElement {
  var captureFrame: CGRect? {
    var p: CFTypeRef?
    var s: CFTypeRef?
    var origin = CGPoint.zero
    var size = CGSize.zero
    guard AXUIElementCopyAttributeValue(self, kAXPositionAttribute as CFString, &p) == .success,
      AXUIElementCopyAttributeValue(self, kAXSizeAttribute as CFString, &s) == .success,
      let p, let s, CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
      AXValueGetValue(p as! AXValue, .cgPoint, &origin),
      AXValueGetValue(s as! AXValue, .cgSize, &size)
    else { return nil }
    return CGRect(origin: origin, size: size)
  }

  package static func focusedFrame(for pid: pid_t) -> CGRect? {
    guard PrivacyPane.accessibilityTrusted else { return nil }
    let app = AXUIElementCreateApplication(pid)
    // Browsers (Chromium/Safari) can briefly stall >60ms on heavy web repaints during scrolling.
    AXUIElementSetMessagingTimeout(app, 0.25)
    for attribute in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
      var value: CFTypeRef?
      if AXUIElementCopyAttributeValue(app, attribute as CFString, &value) == .success,
        let value, CFGetTypeID(value) == AXUIElementGetTypeID()
      {
        let window = value as! AXUIElement
        AXUIElementSetMessagingTimeout(window, 0.25)
        if let frame = window.captureFrame { return frame }
      }
    }
    return nil
  }
}

package extension NSScreen {
  var displayID: CGDirectDisplayID {
    (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
  }
}

package struct CaptureRegion: Codable {
  let display: UInt32
  let rect: CGRect
  let scale: CGFloat
  func restored(on id: UInt32, scale newScale: CGFloat, in bounds: CGRect) -> CGRect? {
    guard display == id, scale > 0 else { return nil }
    let ratio = newScale / scale
    let available = rect.applying(CGAffineTransform(scaleX: ratio, y: ratio)).integral.intersection(
      bounds)
    return available.isEmpty ? nil : available
  }
  package init(display: UInt32, rect: CGRect, scale: CGFloat) {
    self.display = display
    self.rect = rect
    self.scale = scale
  }
  package func save(_ prefs: UserDefaults = AppEnvironment.current.preferences) {
    prefs.set(try? JSONEncoder().encode(self), forKey: "lastRegion")
  }
  static func load(_ prefs: UserDefaults = AppEnvironment.current.preferences) -> Self? {
    guard let data = prefs.data(forKey: "lastRegion") else { return nil }
    return try? JSONDecoder().decode(Self.self, from: data)
  }
  static func size(_ input: String, scale: CGFloat = 1) -> CGSize? {
    let parts = input.lowercased().components(separatedBy: CharacterSet(charactersIn: "×x*: ,"))
      .filter { !$0.isEmpty }
    guard parts.count == 2, let w = Double(parts[0]), let h = Double(parts[1]),
      (1...65535).contains(w * scale), (1...65535).contains(h * scale)
    else { return nil }
    return CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
  }
  static func centered(_ size: CGSize, in bounds: CGRect) -> CGRect {
    let origin = CGPoint(
      x: floor(bounds.midX - size.width / 2), y: floor(bounds.midY - size.height / 2))
    return constrained(CGRect(origin: origin, size: size), aspect: nil, in: bounds)
  }
  static func constrained(_ r: CGRect, aspect: CGFloat?, in bounds: CGRect, anchor: CGPoint? = nil)
    -> CGRect
  {
    var w = r.width
    var h = r.height
    if let aspect, aspect.isFinite, aspect > 0 {
      if w > h * aspect { h = w / aspect } else { w = h * aspect }
      let fit = min(1, bounds.width / max(w, 1), bounds.height / max(h, 1))
      w *= fit
      h *= fit
    }
    w = min(w.rounded(), bounds.width)
    h = min(h.rounded(), bounds.height)
    var x = r.minX
    var y = r.minY
    if let anchor {
      if abs(anchor.x - r.maxX) < abs(anchor.x - r.minX) { x = r.maxX - w }
      if abs(anchor.y - r.maxY) < abs(anchor.y - r.minY) { y = r.maxY - h }
    }
    return CGRect(
      x: min(bounds.maxX - w, max(bounds.minX, x)), y: min(bounds.maxY - h, max(bounds.minY, y)),
      width: w, height: h)
  }
}

@MainActor package final class CaptureSession {
  package enum Start {
    case normal, previous
    case active(pid_t)
    case sized(CGSize)
    case drag(CaptureDrag)
  }
  var countdown: Task<Void, Never>?
  @MainActor func schedule(_ seconds: Int, status: NSStatusItem?, run: @escaping () -> Void) {
    countdown?.cancel()
    countdown = Task { @MainActor [weak self] in
      for n in (1...max(1, seconds)).reversed() {
        guard !Task.isCancelled else { return }
        status?.button?.title = " \(n)"
        try? await Task.sleep(for: .seconds(1))
      }
      guard !Task.isCancelled else { return }
      status?.button?.title = ""
      self?.countdown = nil
      run()
    }
  }
  @MainActor func cancel(_ status: NSStatusItem?) {
    countdown?.cancel()
    countdown = nil
    status?.button?.title = ""
  }

  @MainActor package private(set) static var samples = 0
  @MainActor static func image(
    _ screen: NSScreen, content: SCShareableContent, cursor: Bool, rect: CGRect? = nil,
    windowID: CGWindowID? = nil
  ) async throws -> CGImage {
    guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else {
      throw CocoaError(.fileReadUnknown)
    }
    let s = screen.backingScaleFactor
    if let windowID {
      // Capture an independent window without shadows or opaque backdrop so native macOS
      // rounded corners preserve true transparent alpha instead of black corner triangles.
      guard let window = content.windows.first(where: { $0.windowID == windowID }) else {
        throw CocoaError(.userCancelled)
      }
      return try await captureWindow(
        window, on: screen, scale: s, cursor: cursor, rect: rect)
    }
    let filter: SCContentFilter
    if rect != nil {
      // Scroll controls are visible at session start. Filter their process's
      // windows by ID so another process with the same bundle remains visible.
      filter = SCContentFilter(
        display: display,
        excludingWindows:
          content.windows.filter { $0.owningApplication?.processID == getpid() })
    } else {
      filter = SCContentFilter(
        display: display,
        excludingApplications: content.applications.filter { $0.processID == getpid() },
        exceptingWindows: [])
    }
    let config = SCStreamConfiguration()
    config.width = Int(screen.frame.width * s)
    config.height = Int(screen.frame.height * s)
    if let rect {
      config.sourceRect = CGRect(
        x: rect.minX / s, y: screen.frame.height - rect.maxY / s, width: rect.width / s,
        height: rect.height / s)
      config.width = Int(rect.width)
      config.height = Int(rect.height)
    }
    config.showsCursor = cursor
    config.colorSpaceName = CGColorSpace.sRGB
    samples += 1
    return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
  }

  /// Captures a single window independently with transparent rounded corners (no shadows or
  /// black background corners), cropping accurately in pixels if a sub-rect is requested.
  @MainActor static func captureWindow(
    _ window: SCWindow, on screen: NSScreen, scale s: CGFloat, cursor: Bool, rect: CGRect? = nil
  ) async throws -> CGImage {
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let config = SCStreamConfiguration()
    config.ignoreShadowsSingleWindow = true
    config.shouldBeOpaque = false
    config.backgroundColor = CGColor.clear
    config.showsCursor = cursor
    config.colorSpaceName = CGColorSpace.sRGB
    let fullW = max(1, Int((window.frame.width * s).rounded()))
    let fullH = max(1, Int((window.frame.height * s).rounded()))
    config.width = fullW
    config.height = fullH
    samples += 1
    let fullWindow = try await SCScreenshotManager.captureImage(
      contentFilter: filter, configuration: config)
    guard let rect else { return fullWindow }
    let targetW = max(1, Int(rect.width))
    let targetH = max(1, Int(rect.height))
    let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
    let globalRect = WindowCornerMask.globalRect(
      for: rect, displayFrame: screen.frame, primaryMaxY: primaryMaxY, scale: s)
    let scaleX = CGFloat(fullWindow.width) / max(1, window.frame.width)
    let scaleY = CGFloat(fullWindow.height) / max(1, window.frame.height)
    let ox = ((globalRect.minX - window.frame.minX) * scaleX).rounded()
    let oy = ((globalRect.minY - window.frame.minY) * scaleY).rounded()
    if abs(ox) <= 1, abs(oy) <= 1, fullWindow.width == targetW, fullWindow.height == targetH {
      return fullWindow
    }
    let cropRect = CGRect(x: ox, y: oy, width: CGFloat(targetW), height: CGFloat(targetH))
      .intersection(fullWindow.pixelBounds)
    guard !cropRect.isEmpty, let cropped = fullWindow.cropping(to: cropRect) else {
      throw CocoaError(.userCancelled)
    }
    if cropped.width == targetW && cropped.height == targetH { return cropped }
    guard let ctx = RenderPipeline.bitmap(targetW, targetH) else {
      throw CocoaError(.fileReadUnknown)
    }
    ctx.setBlendMode(.copy)
    ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
    guard let out = ctx.makeImage() else { throw CocoaError(.fileReadUnknown) }
    return out
  }
}

/// Extracts and applies native macOS rounded window corner alpha masks so window captures
/// have clean transparent corners instead of desktop wallpaper or black corner triangles.
enum WindowCornerMask {
  static func globalRect(
    for selection: CGRect, displayFrame: CGRect, primaryMaxY: CGFloat, scale: CGFloat
  ) -> CGRect {
    CGRect(
      x: displayFrame.minX + selection.minX / scale,
      y: primaryMaxY - (displayFrame.minY + selection.maxY / scale),
      width: selection.width / scale,
      height: selection.height / scale)
  }

  /// Identifies an unobstructed window when `selection` is contained inside that window
  /// and aligns with at least one of its corners.
  static func targetWindow(
    for selection: CGRect, displayFrame: CGRect, primaryMaxY: CGFloat, scale: CGFloat,
    windows: [ScrollTarget]
  ) -> ScrollTarget? {
    guard selection.width >= 32, selection.height >= 32, scale > 0 else { return nil }
    let global = globalRect(
      for: selection, displayFrame: displayFrame, primaryMaxY: primaryMaxY, scale: scale)
    let tol: CGFloat = 1.5
    guard
      let index = windows.firstIndex(where: {
        $0.bounds.insetBy(dx: -tol, dy: -tol).contains(global)
      })
    else { return nil }
    let target = windows[index]
    let touchLeft = abs(global.minX - target.bounds.minX) <= tol
    let touchRight = abs(global.maxX - target.bounds.maxX) <= tol
    let touchTop = abs(global.minY - target.bounds.minY) <= tol
    let touchBottom = abs(global.maxY - target.bounds.maxY) <= tol
    guard (touchLeft || touchRight) && (touchTop || touchBottom) else { return nil }
    // Skip masking if another application's window overlaps the selected region in front.
    let probe = global.insetBy(dx: 1, dy: 1)
    if !probe.isEmpty {
      for front in windows[..<index] where front.pid != target.pid {
        if front.bounds.intersects(probe) { return nil }
      }
    }
    return target
  }

  /// Applies only the exterior rounded-corner transparency from `mask` onto `image`,
  /// preserving frozen display content, annotations, and translucent window interiors.
  static func apply(
    to image: CGImage, mask: CGImage, scale: CGFloat, preferMaskEdgeRGB: Bool = true
  ) -> CGImage? {
    let w = image.width
    let h = image.height
    guard w > 0, h > 0, mask.width == w, mask.height == h else { return image }
    let cornerSize = min(max(32, Int((48 * max(1, scale)).rounded())), min(w, h) / 4)
    guard cornerSize >= 4,
      let outCtx = RenderPipeline.bitmap(w, h),
      let maskCtx = RenderPipeline.bitmap(w, h)
    else { return image }
    let bounds = CGRect(x: 0, y: 0, width: w, height: h)
    outCtx.setBlendMode(.copy)
    outCtx.draw(image, in: bounds)
    maskCtx.setBlendMode(.copy)
    maskCtx.draw(mask, in: bounds)
    guard let outPtr = outCtx.data?.assumingMemoryBound(to: UInt8.self),
      let maskPtr = maskCtx.data?.assumingMemoryBound(to: UInt8.self)
    else { return image }
    let outBpr = outCtx.bytesPerRow
    let maskBpr = maskCtx.bytesPerRow
    var modified = false

    for (isRight, isBottom) in [(false, false), (true, false), (false, true), (true, true)] {
      let refX = isRight ? max(0, w - 1 - cornerSize) : min(w - 1, cornerSize)
      let refY = isBottom ? max(0, h - 1 - cornerSize) : min(h - 1, cornerSize)
      let refAlpha = Int(maskPtr[refY * maskBpr + refX * 4 + 3])
      guard refAlpha >= 32 else { continue }
      let cornerX = isRight ? (w - 1) : 0
      let cornerY = isBottom ? (h - 1) : 0
      let outerAlpha = Int(maskPtr[cornerY * maskBpr + cornerX * 4 + 3])
      // Only process corners that actually have transparency outside the rounded shape.
      guard outerAlpha < refAlpha - 8 else { continue }

      let interiorThreshold = refAlpha - 8
      for dy in 0..<cornerSize {
        let y = isBottom ? (h - 1 - dy) : dy
        let oRow = y * outBpr
        let mRow = y * maskBpr
        for dx in 0..<cornerSize {
          let x = isRight ? (w - 1 - dx) : dx
          let mi = mRow + x * 4
          let ma = Int(maskPtr[mi + 3])
          if ma >= interiorThreshold { break }
          let oi = oRow + x * 4
          modified = true
          if ma == 0 {
            outPtr[oi] = 0
            outPtr[oi + 1] = 0
            outPtr[oi + 2] = 0
            outPtr[oi + 3] = 0
          } else if preferMaskEdgeRGB {
            // Use the window's clean premultiplied antialiased edge pixel to remove
            // any 1px desktop-wallpaper color halo around the rounded corner.
            outPtr[oi] = maskPtr[mi]
            outPtr[oi + 1] = maskPtr[mi + 1]
            outPtr[oi + 2] = maskPtr[mi + 2]
            outPtr[oi + 3] = UInt8(min(255, ma * 255 / max(1, refAlpha)))
          } else {
            outPtr[oi] = UInt8(min(255, Int(outPtr[oi]) * ma / refAlpha))
            outPtr[oi + 1] = UInt8(min(255, Int(outPtr[oi + 1]) * ma / refAlpha))
            outPtr[oi + 2] = UInt8(min(255, Int(outPtr[oi + 2]) * ma / refAlpha))
            outPtr[oi + 3] = UInt8(min(255, Int(outPtr[oi + 3]) * ma / refAlpha))
          }
        }
      }
    }
    guard modified else { return image }
    return outCtx.makeImage() ?? image
  }
}

extension Agent {
  @MainActor func begin(_ mode: CaptureSession.Start = .normal, recipe: CaptureRecipe? = nil) {
    guard panels.isEmpty, !busy else { return }
    captureSession.cancel(status)
    busy = true
    Task { @MainActor in await capture(false, start: mode, recipe: recipe) }
  }
  @MainActor func captureMenu() -> NSMenuItem {
    let root = NSMenuItem()
    root.title = tr("capture.more_capture_modes")
    let m = NSMenu()
    m.addItem(
      MenuCommand(tr("actions.repeat_last_region")) { [weak self] in
        self?.begin(.previous)
      })
    m.addItem(
      MenuCommand(tr("actions.active_window")) { [weak self] in
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
          self?.begin(.active(pid))
        }
      })
    m.addItem(
      MenuCommand(tr("capture.custom_dimensions")) { [weak self] in
        guard let value = askText(tr("capture.capture_size_in_pixels"), "800 × 600")
        else {
          return
        }
        guard let size = CaptureRegion.size(value) else {
          NSSound.beep()
          return
        }
        self?.begin(.sized(size))
      })
    let delayed = NSMenuItem()
    delayed.title = tr("capture.delayed_capture")
    let delay = NSMenu()
    for seconds in [3, 5, 10, 0] {
      delay.addItem(
        MenuCommand(seconds == 0 ? tr("capture.custom") : "\(seconds) s") { [weak self] in
          guard let self, !busy, panels.isEmpty else { return }
          let n =
            seconds > 0
            ? seconds
            : (Int(askText(tr("capture.seconds_1_300"), "5") ?? "") ?? 0)
          guard (1...300).contains(n) else { return }
          captureSession.schedule(n, status: status) { [weak self] in self?.begin() }
        })
    }
    delay.addItem(
      MenuCommand(tr("capture.cancel_countdown")) { [weak self] in
        self?.captureSession.cancel(self?.status)
      })
    delayed.submenu = delay
    m.addItem(delayed)
    let cursor = MenuCommand(
      tr("capture.include_pointer"),
      checked: environment.preferences.bool(forKey: "includeCursor")
    ) {}
    cursor.target = self
    cursor.action = #selector(toggleCursor(_:))
    m.addItem(cursor)
    for action in [ShortcutAction.scroll, .ocr, .search] {
      m.command(action.name) { [environment] in ActionRegistry.run(action, environment: environment) }
    }
    root.submenu = m
    return root
  }
  @objc func toggleCursor(_ sender: NSMenuItem) {
    sender.state = sender.state == .on ? .off : .on
    environment.preferences.set(sender.state == .on, forKey: "includeCursor")
  }
}

package extension Editor {
  func dimensions(_ r: CGRect) -> String {
    let factor = logicalUnits ? session.document.scale : 1
    func label(_ n: CGFloat) -> String {
      let value = n / factor
      return value.rounded() == value ? String(Int(value)) : String(Double(value))
    }
    return label(r.width) + " × " + label(r.height) + (logicalUnits ? " pt" : "")
  }
  func regionMenu() {
    let menu = NSMenu()
    menu.addItem(
      MenuCommand(tr("capture.dimensions")) { [weak self] in
        guard let self, let r = selection,
          let value = askText(
            logicalUnits ? "W × H  (pt)" : "W × H  (px)",
            dimensions(r).replacingOccurrences(of: " pt", with: ""))
        else { return }
        guard
          let size = CaptureRegion.size(value, scale: logicalUnits ? session.document.scale : 1),
          size.width <= full.width, size.height <= full.height
        else {
          NSSound.beep()
          return
        }
        aspect = nil
        selection = CaptureRegion.constrained(
          CGRect(origin: r.origin, size: size), aspect: nil, in: full)
        needsDisplay = true
      })
    menu.addItem(
      MenuCommand(tr("capture.use_points_pt"), checked: logicalUnits) {
        [weak self] in
        self?.logicalUnits.toggle()
        self?.needsDisplay = true
      })
    menu.addItem(.separator())
    let options: [(String, CGFloat?)] = [
      (tr("capture.free"), nil),
      (tr("capture.original"), full.width / full.height), ("1:1", 1),
      ("4:3", 4.0 / 3), ("16:9", 16.0 / 9),
    ]
    for (name, ratio) in options {
      menu.addItem(
        MenuCommand(name, checked: ratio == aspect) { [weak self] in self?.chooseRatio(ratio) })
    }
    menu.addItem(
      MenuCommand(tr("capture.custom_ratio")) { [weak self] in
        guard let value = askText(tr("capture.aspect_ratio"), "3:2"),
          let size = CaptureRegion.size(value)
        else { return }
        self?.chooseRatio(size.width / size.height)
      })
    menu.addItem(.separator())
    for mode in BoardMode.allCases {
      menu.addItem(
        MenuCommand(mode.label, checked: mode == board) { [weak self] in self?.changeBoard(mode) })
    }
    menu.addItem(.separator())
    menu.addItem(
      MenuCommand(tr("capture.corner_radius_and_white")) {
        [weak self] in
        guard let self,
          let input = askText(
            tr("capture.radius_border"), "\(frameStyle.radius), \(frameStyle.border)")
        else { return }
        let parts = input.split(separator: ",").compactMap {
          Int($0.trimmingCharacters(in: .whitespaces))
        }
        guard parts.count == 2, (0...128).contains(parts[0]), (0...32).contains(parts[1]) else {
          NSSound.beep()
          return
        }
        frameStyle.radius = parts[0]
        frameStyle.border = parts[1]
      })
    menu.addItem(
      MenuCommand(tr("capture.shadow"), checked: frameStyle.shadow) { [weak self] in
        self?.frameStyle.shadow.toggle()
      })
    if displayID != nil {
      menu.addItem(.separator())
      menu.addItem(
        MenuCommand(tr("capture.refresh_f5_hold_to")) {
          [weak self] in
          self?.refreshScreen()
        })
    }
    menu.popUp(positioning: nil, at: CGPoint(x: bar.midX, y: bar.minY), in: self)
  }
  func chooseRatio(_ ratio: CGFloat?) {
    aspect = ratio
    if let selection {
      self.selection = CaptureRegion.constrained(selection, aspect: ratio, in: full)
    }
    needsDisplay = true
  }
  func refreshScreen(held: Bool = false) {
    guard let id = displayID, let display = NSScreen.screens.first(where: { $0.displayID == id })
    else { return }
    let includeCursor = environment.preferences.bool(forKey: "includeCursor")
    beginRefresh(held: held) {
      let content = try await SCShareableContent.excludingDesktopWindows(
        false, onScreenWindowsOnly: true)
      try Task.checkCancellation()
      return try await CaptureSession.image(
        display, content: content, cursor: includeCursor)
    }
  }
  func releaseRefresh() {
    refreshHeld = false
    // A quick tap must still deliver the first frame.
    if refreshWaiting { stopRefresh() }
  }
  @objc func stopRefresh() {
    guard let task = refreshTask else { return }
    task.cancel()
    refreshTask = nil
    refreshWaiting = false
    refreshHeld = false
    environment.agent.busy = false
  }
  func beginRefresh(held: Bool, frame: @escaping @MainActor () async throws -> CGImage) {
    guard !environment.agent.busy, refreshTask == nil else { return }
    environment.agent.busy = true
    refreshHeld = held
    refreshTask = Task { @MainActor in
      defer { if !Task.isCancelled { stopRefresh() } }
      var interval = 300
      do {
        while !Task.isCancelled {
          let refreshed = try await frame()
          try Task.checkCancellation()
          guard refreshed.pixelBounds == full else { throw CocoaError(.fileReadUnknown) }
          if board == .original {
            session.document.source = refreshed
          } else {
            original = refreshed
          }
          environment.agent.windows = ScrollTarget.ordered()
          environment.agent.detectedWindows = DetectedWindow.ordered()
          rebuildEdges(refreshed)
          needsDisplay = true
          guard refreshHeld else { return }
          refreshWaiting = true
          try await Task.sleep(for: .milliseconds(interval))
          refreshWaiting = false
          interval = 140
        }
      } catch { if !Task.isCancelled { alert(error.localizedDescription) } }
    }
  }
}

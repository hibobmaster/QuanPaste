import AppKit
import Combine
import OSLog
import ScreenCaptureKit
import SwiftUI

private let scrollLog = Logger(subsystem: "com.bobmaster.quanpaste", category: "scroll")

struct ScrollTarget: Equatable {
  let pid: pid_t
  let window: CGWindowID
  let bounds: CGRect
  static func ordered() -> [Self] {
    guard
      let list = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return [] }
    return list.compactMap { w in
      guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
        let id = w[kCGWindowNumber as String] as? UInt32,
        (w[kCGWindowLayer as String] as? Int) == 0,
        (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
        let location = w[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: location),
        rect.width >= 2, rect.height >= 2
      else { return nil }
      return Self(pid: pid, window: id, bounds: rect)
    }
  }
  static func at(_ point: CGPoint, in windows: [Self] = ordered()) -> Self? {
    windows.first { $0.bounds.contains(point) }
  }
  func containedWindow(at point: CGPoint, size: CGSize) -> CGWindowID? {
    let area = CGRect(
      x: point.x - size.width / 2, y: point.y - size.height / 2,
      width: size.width, height: size.height)
    return bounds.contains(area) ? window : nil
  }
  private static func framesNearlyEqual(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1
      && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
  }
  private static func isTransientStatusBubble(_ bar: CGRect, inside frame: CGRect) -> Bool {
    bar.height <= 36 && bar.width < frame.width * 0.7 && frame.contains(bar)
      && bar.minY >= frame.midY
  }
  static func activeWindow(
    for pid: pid_t, windows: [Self], focusedFrame: () -> CGRect?
  ) -> Self? {
    let owned = windows.filter { $0.pid == pid }
    guard let front = owned.first else { return nil }
    // AppKit can overlay a toolbar on the document. Chromium can also place tabs,
    // the address bar, or a small bottom link-preview status bubble in separate
    // layer-zero windows above the page. Require an AX match on the page window.
    let sameWidthHeader =
      owned.count > 1 && abs(front.bounds.minX - owned[1].bounds.minX) <= 1
      && abs(front.bounds.width - owned[1].bounds.width) <= 1
    let bottomBubble =
      owned.count > 1
      && owned.dropFirst().contains { isTransientStatusBubble(front.bounds, inside: $0.bounds) }
    guard sameWidthHeader || bottomBubble, let frame = focusedFrame(),
      let index = owned.firstIndex(where: { framesNearlyEqual($0.bounds, frame) }), index > 0
    else { return front }
    var top = frame.minY
    for bar in owned[..<index].map(\.bounds).sorted(by: { $0.maxY > $1.maxY }) {
      if isTransientStatusBubble(bar, inside: frame) { continue }
      guard abs(bar.minX - frame.minX) <= 1, abs(bar.width - frame.width) <= 1,
        bar.minY <= frame.minY + 1, bar.maxY >= top - 1, bar.maxY <= frame.midY,
        bar.height < frame.height
      else { return front }
      top = min(top, bar.minY)
    }
    return owned[index]
  }
  func isFocused(
    _ point: CGPoint, front: pid_t?, windows: [Self], focusedFrame: () -> CGRect? = { nil }
  ) -> Bool {
    front == pid && Self.at(point, in: windows) == self
      && Self.activeWindow(for: pid, windows: windows, focusedFrame: focusedFrame) == self
  }
  @MainActor func canScroll(_ point: CGPoint) -> Bool {
    PrivacyPane.hasAutoScrollAccess()
      && isFocused(
        point, front: NSWorkspace.shared.frontmostApplication?.processIdentifier,
        windows: Self.ordered(), focusedFrame: { AXUIElement.focusedFrame(for: pid) })
  }
  static let syntheticWheelTag: Int64 = 0x5150_5343

  func wheelEvent(_ distance: Int32, to point: CGPoint, hitWindow: Int) -> CGEvent? {
    guard distance > 0 else { return nil }
    return signedWheelEvent(-distance, to: point, hitWindow: hitWindow)
  }
  func signedWheelEvent(_ delta: Int32, to point: CGPoint, hitWindow: Int) -> CGEvent? {
    guard delta != 0, bounds.contains(point), window != kCGNullWindowID,
      hitWindow == Int(window),
      let event = CGEvent(
        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: delta, wheel2: 0,
        wheel3: 0)
    else { return nil }
    event.location = point
    event.flags = []
    event.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(pid))
    event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticWheelTag)
    return event
  }
  @MainActor func send(_ distance: Int32, to point: CGPoint) -> Bool {
    guard distance > 0 else { return false }
    return postWheel(-distance, to: point)
  }
  @MainActor func sendReverse(_ distance: Int32, to point: CGPoint) -> Bool {
    guard distance > 0 else { return false }
    return postWheel(distance, to: point)
  }
  @MainActor private func postWheel(_ delta: Int32, to point: CGPoint) -> Bool {
    guard canScroll(point), let top = NSScreen.screens.first?.frame.maxY else { return false }
    // Account for popovers, floating panels and our own controls, which are
    // outside the normal-window list. Test the actual delivery point last.
    let hit = NSWindow.windowNumber(
      at: CGPoint(x: point.x, y: top - point.y), belowWindowWithWindowNumber: 0)
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      let event = signedWheelEvent(delta, to: point, hitWindow: hit)
    else { return false }
    // postToPid bypasses WindowServer routing. AppKit then receives window 0
    // and never forwards the event to the scroll view.
    event.post(tap: .cgSessionEventTap)
    return true
  }
}

/// The normal driver checks permission, foreground ownership and geometry on
/// every event. Tests can advance their own synthetic content over a private pipe.
struct ScrollDriver {
  let available: @MainActor (ScrollTarget, CGPoint) -> Bool
  let advance: @MainActor (ScrollTarget, CGPoint, Int32) -> Bool
  let reverse: (@MainActor (ScrollTarget, CGPoint, Int32) -> Bool)?
  let accessState: @MainActor () -> AutoScrollAccess
  let promptPermission: @MainActor (AutoScrollAccess) -> Bool

  init(
    available: @escaping @MainActor (ScrollTarget, CGPoint) -> Bool,
    advance: @escaping @MainActor (ScrollTarget, CGPoint, Int32) -> Bool,
    reverse: (@MainActor (ScrollTarget, CGPoint, Int32) -> Bool)? = nil,
    accessState: @escaping @MainActor () -> AutoScrollAccess = { .granted },
    promptPermission: @escaping @MainActor (AutoScrollAccess) -> Bool = { _ in false }
  ) {
    self.available = available
    self.advance = advance
    self.reverse = reverse
    self.accessState = accessState
    self.promptPermission = promptPermission
  }

  static let system = Self(
    available: { $0.canScroll($1) },
    advance: { $0.send($2, to: $1) },
    reverse: { $0.sendReverse($2, to: $1) },
    accessState: { PrivacyPane.autoScrollAccess() },
    promptPermission: { PrivacyPane.promptAutoScrollAccess($0) })

  @MainActor func send(_ target: ScrollTarget?, to point: CGPoint, distance: Int32) -> Bool {
    guard let target, distance > 0 else { return false }
    return advance(target, point, distance)
  }

  @MainActor func sendReverse(_ target: ScrollTarget?, to point: CGPoint, distance: Int32) -> Bool {
    guard let target, distance > 0, let reverse else { return false }
    return reverse(target, point, distance)
  }
}

struct ScrollRun {
  enum Step: Equatable { case wait, preview, manual, pause, finish, limit }
  var automatic: Bool
  var repeats = 0
  var accepted = 0
  private(set) var missed = 0
  mutating func consume(_ outcome: VerticalStitcher.Outcome) -> Step {
    switch outcome {
    case .duplicate:
      missed = 0
      guard automatic else { return .wait }
      repeats += 1
      if repeats < 3 { return .wait }
      if accepted > 0 { return .finish }
      automatic = false
      return .manual
    case .backward:
      missed = 0
      guard automatic else { return .wait }
      repeats += 1
      if repeats < 3 { return .wait }
      if accepted > 0 { return .finish }
      automatic = false
      return .manual
    case .accepted:
      missed = 0
      repeats = 0
      accepted += 1
      return .preview
    case .uncertain:
      // A manual gesture or its temporary indicator may still be settling.
      // Retry against the last accepted frame without issuing more events.
      missed += 1
      if !automatic && missed < 3 { return .wait }
      automatic = false
      return .pause
    case .limit: return .limit
    }
  }
}

/// Adaptive step planner that keeps the default 45% step on well-behaved scroll views,
/// shrinks on accelerated or heavily-chromed views, and grows gently on slow line-based views.
struct ScrollStepPlanner {
  let base: Int32
  let minStep: Int32
  let maxStep: Int32
  private(set) var current: Int32
  private var smallStreak = 0

  init(viewportPoints: CGFloat) {
    let initial = max(14, Int32(viewportPoints * 0.45))
    base = initial
    minStep = max(8, Int32(viewportPoints * 0.14))
    maxStep = max(initial, Int32(viewportPoints * 0.85))
    current = initial
  }

  mutating func record(shiftPoints: CGFloat, scrollablePoints: CGFloat) {
    let span = max(40, scrollablePoints)
    if shiftPoints > span * 0.65 {
      // Actual displacement consumed too much of the overlap; shrink toward ~45% of span.
      let ratio = max(0.35, (span * 0.45) / max(1, shiftPoints))
      current = max(minStep, Int32((CGFloat(current) * ratio).rounded()))
      smallStreak = 0
    } else if shiftPoints > 0 && shiftPoints < span * 0.16 {
      smallStreak += 1
      if smallStreak >= 2 {
        current = min(maxStep, Int32((CGFloat(current) * 1.5).rounded()))
        smallStreak = 0
      }
    } else {
      smallStreak = 0
    }
  }

  mutating func backoffForOvershoot() -> Int32? {
    guard current > minStep else { return nil }
    let reverseDistance = max(24, current / 2)
    current = max(minStep, current / 2)
    smallStreak = 0
    return reverseDistance
  }
}

actor FrameAssembler {
  var stitch: VerticalStitcher?
  func start(_ image: CGImage) -> Bool {
    stitch = VerticalStitcher(image, maxUndo: 8)
    return stitch != nil
  }
  func append(_ image: CGImage, hintShift: Int? = nil) -> VerticalStitcher.Outcome {
    stitch?.append(image, hintShift: hintShift) ?? .uncertain
  }
  func scrollableSpan() -> Int? { stitch?.lastScrollableSpan }
  func undo() { stitch?.undo() }
  func undoCount() -> Int { stitch?.undoCount ?? 0 }
  func result() -> CGImage? { stitch?.image() }
  func resultWithSelection() -> (CGImage?, CGRect?) {
    (stitch?.image(), stitch?.contentSelection())
  }
  func preview() -> (CGImage?, Int, Int, Bool) {
    (
      stitch?.tailPreview(), stitch?.height ?? 0, stitch?.count ?? 0,
      stitch?.canUndo ?? false
    )
  }
}

private final class NonKeyPanel: Panel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

/// Active-session keyboard & manual-scroll monitor that works without stealing focus
/// from the target window: swallows Esc / Return / Space / Cmd+Z cleanly and detects
/// real user trackpad/wheel scrolling to hand over smoothly from Auto to Manual mode.
@MainActor final class ScrollInputMonitor {
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var globalFallback: Any?
  private var localFallback: Any?
  private weak var owner: ScrollController?

  func start(for controller: ScrollController) {
    stop()
    owner = controller
    if AXIsProcessTrusted() {
      let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
        | (CGEventMask(1) << CGEventType.scrollWheel.rawValue)
      let unmanaged = Unmanaged.passUnretained(self).toOpaque()
      if let port = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask,
        callback: { _, type, event, userInfo in
          guard let userInfo else { return Unmanaged.passUnretained(event) }
          let tag = event.getIntegerValueField(.eventSourceUserData)
          let dy = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
          let lines = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
          let location = event.location
          let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
          let flags = event.flags
          let monitor = Unmanaged<ScrollInputMonitor>.fromOpaque(userInfo).takeUnretainedValue()
          let consumed = MainActor.assumeIsolated {
            monitor.handleTap(
              type: type, tag: tag, dy: dy, lines: lines, location: location, keyCode: keyCode,
              flags: flags)
          }
          return consumed ? nil : Unmanaged.passUnretained(event)
        }, userInfo: unmanaged),
        let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
      {
        tap = port
        source = runLoopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return
      }
    }
    // Fallback when Accessibility is unavailable (manual mode only): observe global/local keys.
    globalFallback = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
      let keyCode = Int64(event.keyCode)
      let flags = event.modifierFlags
      Task { @MainActor in _ = self?.handleKey(keyCode: keyCode, flags: flags) }
    }
    localFallback = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      let consumed = MainActor.assumeIsolated {
        self?.handleKey(keyCode: Int64(event.keyCode), flags: event.modifierFlags) ?? false
      }
      return consumed ? nil : event
    }
  }

  func refreshForPermissionIfNeeded(for controller: ScrollController) {
    guard tap == nil, AXIsProcessTrusted() else { return }
    start(for: controller)
  }

  func stop() {
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    source = nil
    if let tap { CFMachPortInvalidate(tap) }
    tap = nil
    if let globalFallback { NSEvent.removeMonitor(globalFallback) }
    globalFallback = nil
    if let localFallback { NSEvent.removeMonitor(localFallback) }
    localFallback = nil
    owner = nil
  }

  private func handleTap(
    type: CGEventType, tag: Int64, dy: Int64, lines: Int64, location: CGPoint, keyCode: Int64,
    flags: CGEventFlags
  ) -> Bool {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
      return false
    }
    if type == .scrollWheel {
      if tag != ScrollTarget.syntheticWheelTag, dy != 0 || lines != 0,
        owner?.containsQuartzPoint(location) == true
      {
        owner?.handoverToManual()
      }
      return false
    }
    if type == .keyDown {
      var mods: NSEvent.ModifierFlags = []
      if flags.contains(.maskCommand) { mods.insert(.command) }
      if flags.contains(.maskControl) { mods.insert(.control) }
      if flags.contains(.maskAlternate) { mods.insert(.option) }
      if flags.contains(.maskShift) { mods.insert(.shift) }
      return handleKey(keyCode: keyCode, flags: mods)
    }
    return false
  }

  private func handleKey(keyCode: Int64, flags: NSEvent.ModifierFlags) -> Bool {
    guard let owner else { return false }
    let mods = flags.intersection([.command, .control, .option, .shift])
    if mods.isEmpty {
      switch keyCode {
      case 53:  // Esc
        owner.close()
        return true
      case 36, 76:  // Return / Numpad Enter
        if owner.ready { owner.finish() }
        return true
      case 49:  // Space
        owner.togglePause()
        return true
      default:
        return false
      }
    }
    if mods == .command && keyCode == 6 {  // Cmd+Z
      if owner.canUndo { owner.undo() }
      return true
    }
    return false
  }
}

/// Click-through 4-edge visual frame drawn strictly outside the selected capture region,
/// so the user always sees the active scroll area while WindowServer hit-testing inside
/// the region remains completely unobstructed.
@MainActor final class ScrollRegionBorder {
  private var edges = [Panel]()
  private var color: NSColor = .systemBlue
  private var pulseTask: Task<Void, Never>?

  init(display: NSScreen, rect: CGRect, scale: CGFloat) {
    let screenRect = CGRect(
      x: display.frame.minX + rect.minX / scale,
      y: display.frame.minY + rect.minY / scale,
      width: rect.width / scale,
      height: rect.height / scale)
    let t: CGFloat = 2
    let gap: CGFloat = 1
    let frames = [
      CGRect(
        x: screenRect.minX - gap - t, y: screenRect.maxY + gap,
        width: screenRect.width + 2 * (gap + t), height: t),
      CGRect(
        x: screenRect.minX - gap - t, y: screenRect.minY - gap - t,
        width: screenRect.width + 2 * (gap + t), height: t),
      CGRect(
        x: screenRect.minX - gap - t, y: screenRect.minY - gap,
        width: t, height: screenRect.height + 2 * gap),
      CGRect(
        x: screenRect.maxX + gap, y: screenRect.minY - gap,
        width: t, height: screenRect.height + 2 * gap),
    ]
    for raw in frames {
      let clipped = raw.intersection(display.frame)
      guard !clipped.isEmpty, clipped.width >= 1, clipped.height >= 1 else { continue }
      let p = NonKeyPanel(clipped)
      p.level = .screenSaver
      p.ignoresMouseEvents = true
      p.animationBehavior = .none
      p.hasShadow = false
      p.isOpaque = false
      p.backgroundColor = color.withAlphaComponent(0.82)
      p.orderFrontRegardless()
      edges.append(p)
    }
  }

  func setColor(_ newColor: NSColor) {
    guard newColor != color else { return }
    color = newColor
    for edge in edges { edge.backgroundColor = newColor.withAlphaComponent(0.82) }
  }

  func pulse() {
    pulseTask?.cancel()
    for edge in edges { edge.backgroundColor = color.withAlphaComponent(1.0) }
    pulseTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .milliseconds(160))
      guard let self, !Task.isCancelled else { return }
      for edge in self.edges { edge.backgroundColor = self.color.withAlphaComponent(0.82) }
    }
  }

  func setVisible(_ visible: Bool) {
    for edge in edges {
      if visible {
        edge.orderFrontRegardless()
      } else {
        edge.orderOut(nil)
      }
    }
  }

  func close() {
    pulseTask?.cancel()
    pulseTask = nil
    for edge in edges { edge.orderOut(nil) }
    edges.removeAll()
  }
}

@MainActor final class ScrollController: ObservableObject {
  static let panelWidth: CGFloat = 248
  static let expandedHeight: CGFloat = 408
  static let collapsedHeight: CGFloat = 208

  let display: NSScreen
  let rect: CGRect
  let scale: CGFloat
  let target: ScrollTarget?
  private let driver: ScrollDriver
  let point: CGPoint
  let assembler = FrameAssembler()
  var panel: Panel?
  private var border: ScrollRegionBorder?
  private let inputMonitor = ScrollInputMonitor()
  var task: Task<Void, Never>?
  var run: ScrollRun
  var stepPlanner: ScrollStepPlanner
  var shouldActivateTarget = false
  private var promptingPermission = false
  private var frameCount = 0
  @Published var preview: NSImage?
  @Published var info = ""
  @Published var stitchedHeight = 0
  @Published var frames = 0
  @Published var hint = ""
  @Published var paused = false
  @Published var warning = false
  @Published var canUndo = false
  @Published var undoCount = 0
  @Published var ready = false
  @Published var automatic: Bool
  @Published var collapsed = false

  init(display: NSScreen, rect: CGRect, driver: ScrollDriver = .system) {
    self.driver = driver
    self.display = display
    self.rect = rect
    scale = display.backingScaleFactor
    point = CGPoint(
      x: display.frame.minX + rect.midX / scale,
      y: (NSScreen.screens.first?.frame.maxY ?? 0) - display.frame.minY - rect.midY / scale)
    target = ScrollTarget.at(point)
    let auto: Bool
    if let target { auto = driver.available(target, point) } else { auto = false }
    automatic = auto
    run = ScrollRun(automatic: auto)
    stepPlanner = ScrollStepPlanner(viewportPoints: rect.height / scale)
  }

  func present() {
    let f = display.visibleFrame
    let panelWidth = Self.panelWidth
    let panelHeight = collapsed ? Self.collapsedHeight : Self.expandedHeight
    let screenRect = CGRect(
      x: display.frame.minX + rect.minX / scale,
      y: display.frame.minY + rect.minY / scale,
      width: rect.width / scale,
      height: rect.height / scale)
    let x: CGFloat
    if screenRect.maxX + 14 + panelWidth <= f.maxX - 8 {
      x = screenRect.maxX + 14
    } else if screenRect.minX - 14 - panelWidth >= f.minX + 8 {
      x = screenRect.minX - 14 - panelWidth
    } else {
      x = point.x > f.midX ? f.minX + 16 : f.maxX - panelWidth - 16
    }
    let y = min(max(f.minY + 12, screenRect.midY - panelHeight / 2), f.maxY - panelHeight - 12)
    border = ScrollRegionBorder(display: display, rect: rect, scale: scale)
    let p = NonKeyPanel(CGRect(x: x, y: y, width: panelWidth, height: panelHeight))
    p.level = .screenSaver
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = true
    p.isMovableByWindowBackground = true
    p.contentView = NSHostingView(rootView: ScrollControls(model: self))
    p.orderFrontRegardless()
    panel = p
    inputMonitor.start(for: self)
    start()
  }

  func toggleCollapsed() {
    collapsed.toggle()
    guard let panel else { return }
    let targetHeight = collapsed ? Self.collapsedHeight : Self.expandedHeight
    let old = panel.frame
    var next = CGRect(
      x: old.minX, y: old.maxY - targetHeight, width: Self.panelWidth, height: targetHeight)
    let visible = display.visibleFrame
    if next.minY < visible.minY + 8 { next.origin.y = visible.minY + 8 }
    if next.maxY > visible.maxY - 8 { next.origin.y = visible.maxY - 8 - targetHeight }
    panel.setFrame(
      next, display: true,
      animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
  }

  var manualHint: String {
    tr("请在选区内向下滚动，支持连续滚动", "請在選取範圍內向下捲動，支援連續捲動", "Scroll down smoothly in the selected area")
  }

  var heightRatioLabel: String? {
    guard stitchedHeight > 0, rect.height > 0 else { return nil }
    let ratio = Double(stitchedHeight) / Double(rect.height)
    guard ratio >= 1.15 else { return nil }
    return String(format: "%.1f×", ratio)
  }

  private func updateBorderColor() {
    if paused || warning {
      border?.setColor(.systemOrange)
    } else if automatic {
      border?.setColor(.systemBlue)
    } else {
      border?.setColor(.systemGreen)
    }
  }

  func snapshot(_ content: SCShareableContent) async throws -> CGImage {
    guard display.backingScaleFactor == scale, NSScreen.screens.contains(display),
      let target, ScrollTarget.at(point) == target
    else { throw CocoaError(.userCancelled) }
    let size = CGSize(width: rect.width / scale, height: rect.height / scale)
    return try await CaptureSession.image(
      display, content: content, cursor: false, rect: rect,
      windowID: target.containedWindow(at: point, size: size))
  }

  func setAutomatic(_ enabled: Bool) {
    guard enabled != automatic || paused else { return }
    if enabled {
      let access = driver.accessState()
      if access != .granted {
        promptForAutoScrollPermission(access)
        return
      }
      if panel != nil {
        inputMonitor.refreshForPermissionIfNeeded(for: self)
      }
      shouldActivateTarget = true
      automatic = true
      start()
    } else {
      automatic = false
      start()
    }
  }

  private func promptForAutoScrollPermission(_ access: AutoScrollAccess) {
    guard !promptingPermission else { return }
    promptingPermission = true
    defer { promptingPermission = false }

    let wasPresented = panel != nil
    let wasPaused = paused
    task?.cancel()
    task = nil
    if wasPresented {
      inputMonitor.stop()
      border?.setVisible(false)
      panel?.orderOut(nil)
    }

    let tookAction = driver.promptPermission(access)

    if wasPresented, panel != nil {
      border?.setVisible(true)
      panel?.orderFrontRegardless()
      inputMonitor.start(for: self)
    }

    if driver.accessState() == .granted {
      shouldActivateTarget = true
      automatic = true
      start()
      return
    }

    automatic = false
    run.automatic = false
    let section = PrivacyPane.accessibility.section
    if tookAction {
      if access == .needsPostEventRelaunch {
        pause(
          tr(
            "请重新启动应用以启用自动滚动，或继续手动滚动",
            "請重新啟動 App 以啟用自動捲動，或繼續手動捲動",
            "Relaunch the app to enable Auto-scroll, or continue manually."))
      } else {
        pause(
          tr(
            "授权后请切回目标窗口，再点击「自动」开始",
            "授權後請切回目標視窗，再點按「自動」開始",
            "After granting access, refocus the target window and click Auto."))
      }
    } else if wasPaused {
      pause(
        tr(
          "需要「\(section)」权限才能自动滚动，可继续手动滚动",
          "需要「\(section)」權限才能自動捲動，可繼續手動捲動",
          "\(section) permission is required for Auto-scroll. You can continue manually."))
    } else {
      let manualFallbackHint = tr(
        "未授权「\(section)」，继续手动滚动",
        "未授權「\(section)」，繼續手動捲動",
        "\(section) not granted. Continuing manual scroll.")
      if wasPresented {
        start(initialHint: manualFallbackHint)
      } else {
        paused = false
        warning = false
        updateBorderColor()
        hint = manualFallbackHint
      }
    }
  }

  func toggleAutomatic() {
    setAutomatic(!automatic)
  }

  func togglePause() {
    if paused {
      start()
    } else {
      pause(tr("已暂停，按空格或点击继续", "已暫停，按空白鍵或點按繼續", "Paused. Press Space or click Resume."))
    }
  }

  func containsQuartzPoint(_ quartzPoint: CGPoint) -> Bool {
    let top = NSScreen.screens.first?.frame.maxY ?? 0
    let appKit = CGPoint(x: quartzPoint.x, y: top - quartzPoint.y)
    let screenRect = CGRect(
      x: display.frame.minX + rect.minX / scale,
      y: display.frame.minY + rect.minY / scale,
      width: rect.width / scale,
      height: rect.height / scale)
    return screenRect.contains(appKit)
  }

  /// Seamlessly hands over from Auto to Manual when the user manually scrolls with
  /// their trackpad or mouse wheel instead of fighting their gesture.
  func handoverToManual() {
    guard automatic, !paused else { return }
    automatic = false
    run.automatic = false
    updateBorderColor()
    start()
    hint = tr("检测到手动滚动，已切换为手动模式", "偵測到手動捲動，已切換為手動模式", "Manual scroll detected. Switched to manual.")
  }

  private func logFocusDiagnostic(_ reason: String) {
    let front = NSWorkspace.shared.frontmostApplication
    let frontPid = front?.processIdentifier ?? -1
    let frontName = front?.localizedName ?? "nil"
    let windows = ScrollTarget.ordered()
    let atPt = ScrollTarget.at(point, in: windows)
    let targetPid = target?.pid ?? -1
    let targetWin = target?.window ?? 0
    let axFrame = target.flatMap { AXUIElement.focusedFrame(for: $0.pid) }
    let activeWin = target.flatMap {
      ScrollTarget.activeWindow(for: $0.pid, windows: windows) { axFrame }
    }
    let top = NSScreen.screens.first?.frame.maxY ?? 0
    let hit = NSWindow.windowNumber(
      at: CGPoint(x: point.x, y: top - point.y), belowWindowWithWindowNumber: 0)
    scrollLog.notice(
      "\(reason, privacy: .public): nsAppActive=\(NSApp.isActive) front=\(frontName, privacy: .public)(\(frontPid)) targetPid=\(targetPid) targetWin=\(targetWin) atPtWin=\(atPt?.window ?? 0) activeWin=\(activeWin?.window ?? 0) hitWin=\(hit) targetBounds=\(String(describing: self.target?.bounds), privacy: .public) axFrame=\(String(describing: axFrame), privacy: .public) rect=\(String(describing: self.rect), privacy: .public) pt=\(String(describing: self.point), privacy: .public)"
    )
  }

  private func activateTargetIfRequested() async {
    guard shouldActivateTarget else { return }
    shouldActivateTarget = false
    guard let target, driver.accessState() == .granted else { return }
    if NSApp.isActive || !driver.available(target, point) {
      if let running = NSRunningApplication(processIdentifier: target.pid) {
        if NSApp.isActive {
          NSApp.yieldActivation(to: running)
        }
        running.activate()
      }
      for _ in 0..<10 {
        try? await Task.sleep(for: .milliseconds(50))
        if Task.isCancelled { return }
        if !NSApp.isActive && driver.available(target, point) { break }
      }
    }
    let canAuto = driver.available(target, point)
    if !canAuto { logFocusDiagnostic("activateTargetIfRequested_failed") }
    automatic = canAuto
    run.automatic = canAuto
  }

  private func isSameAppUnobstructed(_ target: ScrollTarget) -> Bool {
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid,
      ScrollTarget.at(point) == target,
      let top = NSScreen.screens.first?.frame.maxY
    else { return false }
    let hit = NSWindow.windowNumber(
      at: CGPoint(x: point.x, y: top - point.y), belowWindowWithWindowNumber: 0)
    return hit == Int(target.window)
  }

  /// Checks whether the target window is still focused. If the target app is still frontmost
  /// and unobstructed at `point`, tolerates a brief transient browser AX/tooltip hiccup by
  /// re-checking once after 140ms before reporting lost focus.
  private func isTargetAvailable() async throws -> Bool {
    guard let target else { return false }
    if driver.available(target, point) { return true }
    guard isSameAppUnobstructed(target) else {
      logFocusDiagnostic("lostFocus_immediate")
      return false
    }
    try await Task.sleep(for: .milliseconds(140))
    try Task.checkCancellation()
    let ok = driver.available(target, point)
    if !ok { logFocusDiagnostic("lostFocus_after_retry") }
    return ok
  }

  private func sendStep(_ step: Int32) async throws -> Bool {
    if driver.send(target, to: point, distance: step) { return true }
    guard let target, isSameAppUnobstructed(target) else {
      logFocusDiagnostic("sendStep_failed_immediate")
      return false
    }
    try await Task.sleep(for: .milliseconds(140))
    try Task.checkCancellation()
    let ok = driver.send(target, to: point, distance: step)
    if !ok { logFocusDiagnostic("sendStep_failed_after_retry") }
    return ok
  }

  func start(initialHint: String? = nil) {
    task?.cancel()
    paused = false
    warning = false
    updateBorderColor()
    hint = automatic ? tr("准备自动滚动", "準備自動捲動", "Preparing to scroll") : (initialHint ?? manualHint)
    run = ScrollRun(automatic: automatic, accepted: max(0, frameCount - 1))
    task = Task { @MainActor in
      do {
        await activateTargetIfRequested()
        try Task.checkCancellation()
        updateBorderColor()
        hint = automatic ? tr("准备自动滚动", "準備自動捲動", "Preparing to scroll") : (initialHint ?? manualHint)
        let content = try await SCShareableContent.excludingDesktopWindows(
          false, onScreenWindowsOnly: true)
        if !ready {
          let first = try await snapshot(content)
          try Task.checkCancellation()
          guard await assembler.start(first) else { throw CocoaError(.fileReadTooLarge) }
          await update()
          ready = true
        }
        var settleRetries = 0
        var recoveredThisStep = false
        while !Task.isCancelled {
          if automatic {
            let step = stepPlanner.current
            guard try await sendStep(step) else {
              automatic = false
              run.automatic = false
              updateBorderColor()
              hint = driver.accessState() == .granted
                ? tr("请切换到目标窗口并手动滚动", "請切換至目標視窗並手動捲動", "Focus the target and scroll manually")
                : tr(
                  "缺少「\(PrivacyPane.accessibility.section)」权限，已切换为手动模式",
                  "缺少「\(PrivacyPane.accessibility.section)」權限，已切換為手動模式",
                  "\(PrivacyPane.accessibility.section) permission required. Switched to manual.")
              continue
            }
            hint = tr("自动向下滚动中…", "自動向下捲動中…", "Scrolling down…")
            try await Task.sleep(for: .milliseconds(220))
            let frame = try await settledFrame(content)
            try Task.checkCancellation()
            if !(try await isTargetAvailable()) {
              automatic = false
              pause(tr("目标已失去焦点，请恢复窗口后继续", "目標已失去焦點，請恢復視窗後繼續", "Target lost focus. Refocus it to resume."))
              return
            }
            let expectedPixels = Int((CGFloat(step) * scale).rounded())
            var outcome = await assembler.append(frame, hintShift: expectedPixels)
            try Task.checkCancellation()

            // Retry once if the page was still mid-transition (e.g. smooth scroll / lazy load).
            if outcome == .uncertain, settleRetries < 1 {
              settleRetries += 1
              try await Task.sleep(for: .milliseconds(180))
              let retryFrame = try await settledFrame(content)
              try Task.checkCancellation()
              if !(try await isTargetAvailable()) {
                automatic = false
                pause(tr("目标已失去焦点，请恢复窗口后继续", "目標已失去焦點，請恢復視窗後繼續", "Target lost focus. Refocus it to resume."))
                return
              }
              outcome = await assembler.append(retryFrame, hintShift: expectedPixels)
              try Task.checkCancellation()
            }

            // If still uncertain, attempt automatic overshoot recovery by backing up half a step
            // and halving future step sizes.
            if outcome == .uncertain, !recoveredThisStep,
              let reverseStep = stepPlanner.backoffForOvershoot(),
              driver.sendReverse(target, to: point, distance: reverseStep)
            {
              recoveredThisStep = true
              settleRetries = 0
              hint = tr("步长偏大，正在自动微调…", "步幅偏大，正在自動微調…", "Step too large, auto-adjusting…")
              try await Task.sleep(for: .milliseconds(240))
              let recoveredFrame = try await settledFrame(content)
              try Task.checkCancellation()
              if !(try await isTargetAvailable()) {
                automatic = false
                pause(tr("目标已失去焦点，请恢复窗口后继续", "目標已失去焦點，請恢復視窗後繼續", "Target lost focus. Refocus it to resume."))
                return
              }
              outcome = await assembler.append(
                recoveredFrame, hintShift: Int((CGFloat(stepPlanner.current) * scale).rounded()))
              try Task.checkCancellation()
              if outcome == .duplicate || outcome == .backward {
                continue
              }
            }

            if case .accepted(let shift) = outcome {
              settleRetries = 0
              recoveredThisStep = false
              let span = await assembler.scrollableSpan() ?? Int(rect.height)
              stepPlanner.record(
                shiftPoints: CGFloat(shift) / scale,
                scrollablePoints: CGFloat(span) / scale)
            } else {
              settleRetries = 0
              recoveredThisStep = false
            }

            switch run.consume(outcome) {
            case .preview:
              warning = false
              updateBorderColor()
              await update()
            case .wait: break
            case .manual:
              automatic = false
              hint = tr("没有位移，请手动滚动", "沒有位移，請手動捲動", "No movement. Scroll manually.")
            case .pause:
              scrollLog.notice("auto_pause_no_overlap step=\(step) accepted=\(self.run.accepted) rect=\(String(describing: self.rect), privacy: .public)")
              automatic = false
              pause(tr("未能对齐，请向回滚动一些再继续", "未能對齊，請往回捲動一點再繼續", "No overlap. Scroll back slightly, then resume."))
              return
            case .limit:
              finish(limit: true)
              return
            case .finish:
              finish()
              return
            }
          } else {
            // Fluid manual mode: sample continuously without blocking on trackpad inertia,
            // ignore upward bounce, and auto-reconnect if user scrolls too fast and backs up.
            try await Task.sleep(for: .milliseconds(95))
            let frame = try await snapshot(content)
            try Task.checkCancellation()
            let outcome = await assembler.append(frame)
            try Task.checkCancellation()
            switch outcome {
            case .accepted(let shift):
              _ = run.consume(.accepted(shift))
              warning = false
              updateBorderColor()
              hint = manualHint
              await update()
            case .duplicate:
              _ = run.consume(.duplicate)
            case .backward:
              _ = run.consume(.backward)
              if !warning {
                hint = tr("检测到向上滚动，请继续向下滚动", "偵測到向上捲動，請繼續向下捲動", "Scrolled up. Continue scrolling down.")
              }
            case .uncertain:
              warning = true
              updateBorderColor()
              hint = tr(
                "滚动过快未能对齐，缓慢回滚一点即可自动衔接",
                "捲動過快未能對齊，緩慢回捲一點即可自動銜接",
                "No overlap. Scroll back slightly to reconnect.")
            case .limit:
              finish(limit: true)
              return
            }
          }
        }
      } catch is CancellationError {} catch {
        guard !Task.isCancelled else { return }
        scrollLog.notice("scroll_loop_error: \(error.localizedDescription, privacy: .public)")
        logFocusDiagnostic("scroll_loop_error")
        pause(tr("目标窗口已改变或采集失败，请恢复后重试", "目標視窗已變更或擷取失敗，請恢復後重試", "Restore the target window and retry."))
      }
    }
  }

  /// Waits for vertical scroll motion to settle. Tolerates localized animations (GIFs,
  /// spinners, fading overlay scrollbars) and always returns the latest frame rather than
  /// aborting automatic scrolling prematurely.
  func settledFrame(_ content: SCShareableContent) async throws -> CGImage {
    var previous = try await snapshot(content)
    for _ in 0..<7 {
      try await Task.sleep(for: .milliseconds(70))
      let frame = try await snapshot(content)
      try Task.checkCancellation()
      let settled = await Task.detached(priority: .userInitiated) { [previous] in
        guard let a = ScanLines(previous), let b = ScanLines(frame) else { return false }
        return a.isSettled(b)
      }.value
      try Task.checkCancellation()
      if settled { return frame }
      previous = frame
    }
    return previous
  }

  func update() async {
    let (thumb, h, n, undo) = await assembler.preview()
    let depth = await assembler.undoCount()
    let grew = n > frameCount && frameCount > 0
    preview = thumb.map { NSImage(cgImage: $0, size: .zero) }
    stitchedHeight = h
    frames = n
    info = "\(Int(rect.width)) × \(h) · \(n)"
    frameCount = n
    canUndo = undo
    undoCount = depth
    if grew { border?.pulse() }
  }

  func pause(_ message: String) {
    task?.cancel()
    paused = true
    warning = false
    updateBorderColor()
    hint = message
  }

  func undo() {
    pause(tr("已暂停，回滚页面后继续", "已暫停，回捲頁面後繼續", "Paused. Scroll back before resuming."))
    task = Task {
      await assembler.undo()
      await update()
    }
  }

  func close(preserveRequest: Bool = false) {
    if !preserveRequest { app.complete(CommandReply(error: CommandFailure.cancelled)) }
    inputMonitor.stop()
    task?.cancel()
    task = nil
    border?.close()
    border = nil
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
    app.scrolling = nil
    app.busy = false
  }

  func finish(limit: Bool = false, quickCopy: Bool = false) {
    task?.cancel()
    ready = false
    task = Task {
      let (result, contentSelection) = await assembler.resultWithSelection()
      guard !Task.isCancelled else { return }
      let captureScale = scale
      let targetDisplay = display
      close(preserveRequest: true)
      guard let result else {
        app.complete(CommandReply(error: CommandFailure.failed))
        alert(tr("拼接失败", "拼接失敗", "Stitching failed"))
        return
      }
      if limit {
        alert(tr("达到尺寸上限，保留已拼接部分。", "已達尺寸上限，保留已拼接部分。", "Size limit reached. Keeping accepted frames."))
      }
      if quickCopy {
        let cropped: CGImage
        if let sel = contentSelection,
          let cut = result.cropping(
            to: CGRect(
              x: sel.minX, y: CGFloat(result.height) - sel.maxY, width: sel.width,
              height: sel.height))
        {
          cropped = cut
        } else {
          cropped = result
        }
        let style = FrameStyle()
        let finalImg = style.render(cropped) ?? cropped
        let logicalSize = NSSize(
          width: CGFloat(finalImg.width) / captureScale,
          height: CGFloat(finalImg.height) / captureScale)
        if app.interactive != nil {
          try? await app.returnImage(finalImg)
          return
        }
        do {
          try await ImageTransfer.copy(
            finalImg, size: logicalSize, withFile: defaults.bool(forKey: "copyWithFile"))
          let historyLimit = defaults.bool(forKey: "history") ? defaults.integer(forKey: "limit") : 0
          if historyLimit > 0 {
            try? await Store.shared.add(
              finalImg, limit: historyLimit, id: UUID().uuidString.lowercased(), snapshot: nil)
            NotificationCenter.default.post(name: .shotsChanged, object: nil)
          }
          if defaults.bool(forKey: "autoExport") {
            let config = Export().fitting(finalImg)
            _ = try? await Store.shared.quickSave(finalImg, config)
          }
        } catch {
          alert(error.localizedDescription)
        }
        return
      }
      app.edit(
        ImageDocument(source: result, scale: captureScale, selection: contentSelection),
        on: targetDisplay)
    }
  }
}

struct ScrollControls: View {
  @ObservedObject var model: ScrollController

  private var statusColor: Color {
    if model.paused || model.warning { return .orange }
    return model.automatic ? .blue : .green
  }

  private var statusTitle: String {
    if model.paused { return tr("已暂停", "已暫停", "Paused") }
    if model.warning { return tr("请回滚对齐", "請回捲對齊", "Scroll back") }
    return model.automatic
      ? tr("自动滚动中", "自動捲動中", "Auto-scrolling") : tr("手动滚动中", "手動捲動中", "Manual scroll")
  }

  var body: some View {
    VStack(spacing: 10) {
      // Header: live status dot + clear mode state + collapse button
      HStack(alignment: .center, spacing: 8) {
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 6) {
            Circle()
              .fill(statusColor)
              .frame(width: 8, height: 8)
              .shadow(color: statusColor.opacity(0.5), radius: 3)
            Text(statusTitle)
              .font(.system(size: 13, weight: .semibold))
              .lineLimit(1)
          }
          Text(model.info.isEmpty ? tr("准备中…", "準備中…", "Preparing…") : model.info)
            .font(.system(size: 10.5).monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        Spacer(minLength: 4)
        Button {
          model.toggleCollapsed()
        } label: {
          Image(systemName: model.collapsed ? "chevron.down" : "chevron.up")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 22, height: 22)
            .background(Color.primary.opacity(0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .help(
          model.collapsed
            ? tr("展开实时预览", "展開即時預覽", "Show preview") : tr("收起预览", "收合預覽", "Hide preview"))
      }

      // Collapsible live tail preview with height ratio badge
      if !model.collapsed {
        ZStack(alignment: .bottomTrailing) {
          RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color.primary.opacity(0.05))
          if let preview = model.preview {
            Image(nsImage: preview)
              .resizable()
              .scaledToFit()
              .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
              .padding(3)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          } else {
            VStack(spacing: 6) {
              ProgressView().controlSize(.small)
              Text(tr("正在采集首帧…", "正在擷取首幀…", "Capturing…"))
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
          }
          if let ratio = model.heightRatioLabel {
            Text(ratio)
              .font(.system(size: 10, weight: .semibold).monospacedDigit())
              .foregroundStyle(.white)
              .padding(.horizontal, 6)
              .padding(.vertical, 2)
              .background(.black.opacity(0.62), in: Capsule())
              .padding(6)
          }
        }
        .frame(height: 172)
        .overlay(
          RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(
            (model.warning || model.paused)
              ? Color.orange.opacity(0.55) : Color.primary.opacity(0.1),
            lineWidth: 0.75)
        )
      }

      // Contextual status hint
      Text(model.hint)
        .font(.system(size: 11))
        .foregroundStyle((model.warning || model.paused) ? .orange : .secondary)
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .frame(maxWidth: .infinity, minHeight: 28)

      // Mode switcher ([ Auto | Manual ]) + Pause/Resume + Undo
      HStack(spacing: 6) {
        HStack(spacing: 2) {
          modePill(tr("自动", "自動", "Auto"), active: model.automatic) {
            model.setAutomatic(true)
          }
          modePill(tr("手动", "手動", "Manual"), active: !model.automatic) {
            model.setAutomatic(false)
          }
        }
        .padding(2)
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

        Spacer(minLength: 2)

        iconActionButton(
          systemName: model.paused ? "play.fill" : "pause.fill",
          help: model.paused
            ? tr("继续（空格）", "繼續（空白鍵）", "Resume (Space)")
            : tr("暂停（空格）", "暫停（空白鍵）", "Pause (Space)")
        ) {
          model.togglePause()
        }

        Button {
          model.undo()
        } label: {
          HStack(spacing: 2) {
            Image(systemName: "arrow.uturn.backward")
              .font(.system(size: 11, weight: .medium))
            if model.undoCount > 1 {
              Text("\(model.undoCount)").font(.system(size: 10, weight: .medium).monospacedDigit())
            }
          }
          .frame(minWidth: 26, minHeight: 24)
          .padding(.horizontal, model.undoCount > 1 ? 5 : 0)
          .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .opacity(model.canUndo ? 1 : 0.38)
        .disabled(!model.canUndo)
        .help(tr("撤销上一帧（⌘Z，最多 8 步）", "復原上一幀（⌘Z，最多 8 步）", "Undo last frame (⌘Z, up to 8)"))
      }

      Divider().opacity(0.5)

      // Primary actions: Cancel, Quick Copy, Finish
      HStack(spacing: 6) {
        Button(tr("取消", "取消", "Cancel")) {
          model.close()
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .help(tr("取消滚动截图（Esc）", "取消捲動截圖（Esc）", "Cancel (Esc)"))

        Button {
          model.finish(quickCopy: true)
        } label: {
          Image(systemName: "doc.on.doc")
            .font(.system(size: 12, weight: .medium))
            .frame(width: 20, height: 16)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .disabled(!model.ready)
        .help(tr("直接复制到剪贴板", "直接複製至剪貼簿", "Copy directly to clipboard"))

        Button {
          model.finish()
        } label: {
          Text(tr("完成", "完成", "Done"))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.regular)
        .disabled(!model.ready)
        .help(tr("完成并进入编辑（回车）", "完成並進入編輯（Return）", "Finish and edit (Return)"))
      }

      Text(tr("空格 暂停 · ⏎ 完成 · Esc 取消", "空白鍵 暫停 · ⏎ 完成 · Esc 取消", "Space Pause · ⏎ Done · Esc Cancel"))
        .font(.system(size: 10))
        .foregroundStyle(.tertiary)
        .lineLimit(1)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 11)
    .frame(
      width: ScrollController.panelWidth,
      height: model.collapsed ? ScrollController.collapsedHeight : ScrollController.expandedHeight,
      alignment: .top
    )
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(
        (model.warning || model.paused)
          ? Color.orange.opacity(0.45) : Color.primary.opacity(0.14),
        lineWidth: 0.75)
    )
  }

  private func modePill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 11, weight: active ? .semibold : .regular))
        .foregroundStyle(active ? Color.primary : Color.secondary)
        .padding(.horizontal, 10)
        .frame(height: 20)
        .background(
          active ? Color(nsColor: .controlBackgroundColor) : Color.clear,
          in: RoundedRectangle(cornerRadius: 5, style: .continuous)
        )
        .shadow(color: active ? .black.opacity(0.12) : .clear, radius: 1, y: 0.5)
    }
    .buttonStyle(.plain)
  }

  private func iconActionButton(
    systemName: String, help: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.system(size: 11, weight: .medium))
        .frame(width: 26, height: 24)
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
    .buttonStyle(.plain)
    .help(help)
  }
}

extension Editor {
  func startScroll() {
    guard let id = displayID, let display = NSScreen.screens.first(where: { $0.displayID == id }),
      let rect = selection?.integral.intersection(full), rect.width >= 64, rect.height >= 80
    else {
      alert(
        tr(
          "请先在屏幕上选择至少 64 × 80 像素的窗口内容。", "請先在螢幕上選取至少 64 × 80 像素的視窗內容。",
          "Select at least 64 × 80 pixels of window content."))
      return
    }
    guard marks.isEmpty, board == .original else {
      alert(tr("请在添加标注前启动滚动截图。", "請在加入標註前啟動捲動截圖。", "Start scrolling before adding annotations."))
      return
    }
    let model = ScrollController(display: display, rect: rect)
    guard model.target != nil else {
      alert(
        tr(
          "未找到可滚动窗口，请框选目标窗口内部的内容。", "找不到可捲動的視窗，請框選目標視窗內部的內容。",
          "No target window found. Select content inside a window."))
      return
    }
    // If QuanPaste was activated (e.g. via mouse-clicking the menu bar or overflow menu)
    // or the user selected a background window, cleanly hand activation back to the target
    // window once before starting auto-scroll.
    if PrivacyPane.hasAutoScrollAccess(),
      NSApp.isActive || !model.automatic
    {
      model.shouldActivateTarget = true
    }
    CaptureRegion(display: id, rect: rect, scale: scale).save()
    // Closing a screen-saver panel can leave its fading surface in the
    // WindowServer hit test even after close() returns.
    for overlay in app.panels {
      overlay.ignoresMouseEvents = true
      overlay.animationBehavior = .none
      overlay.orderOut(nil)
    }
    app.end(preserveRequest: true)
    app.busy = true
    app.scrolling = model
    model.present()
  }
}

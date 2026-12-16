package import AppKit
import Foundation

package struct ScrollTarget: Equatable {
  package let pid: pid_t
  package let window: CGWindowID
  package let bounds: CGRect
  package static func ordered() -> [Self] {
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
  package static func at(_ point: CGPoint, in windows: [Self] = ordered()) -> Self? {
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
  @MainActor package func canScroll(_ point: CGPoint) -> Bool {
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
package struct ScrollDriver {
  let available: @MainActor (ScrollTarget, CGPoint) -> Bool
  let advance: @MainActor (ScrollTarget, CGPoint, Int32) -> Bool
  let reverse: (@MainActor (ScrollTarget, CGPoint, Int32) -> Bool)?
  let accessState: @MainActor () -> AutoScrollAccess
  let promptPermission: @MainActor (AutoScrollAccess) -> Bool

  package init(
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

  package static let system = Self(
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

package struct ScrollRun {
  enum Step: Equatable { case wait, preview, manual, pause, finish, limit }
  var automatic: Bool
  package var repeats = 0
  package var accepted = 0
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

package actor FrameAssembler {
  var stitch: VerticalStitcher?
  func start(_ image: CGImage) -> Bool {
    stitch = VerticalStitcher(image, maxUndo: 8)
    return stitch != nil
  }
  func append(_ image: CGImage, hintShift: Int? = nil) -> VerticalStitcher.Outcome {
    stitch?.append(image, hintShift: hintShift) ?? .uncertain
  }
  func scrollableSpan() -> Int? { stitch?.lastScrollableSpan }
  package func undo() { stitch?.undo() }
  func undoCount() -> Int { stitch?.undoCount ?? 0 }
  func result() -> CGImage? { stitch?.image() }
  func resultWithSelection() -> (CGImage?, CGRect?) {
    (stitch?.image(), stitch?.contentSelection())
  }
  package func preview() -> (CGImage?, Int, Int, Bool) {
    (
      stitch?.tailPreview(), stitch?.height ?? 0, stitch?.count ?? 0,
      stitch?.canUndo ?? false
    )
  }
}


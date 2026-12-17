package import AppKit
package import Combine
import ScreenCaptureKit
import SwiftUI

@MainActor package final class ScrollController: ObservableObject {
  static let panelWidth: CGFloat = 248
  static let expandedHeight: CGFloat = 408
  static let collapsedHeight: CGFloat = 208

  let environment: AppEnvironment
  let display: NSScreen
  let rect: CGRect
  let scale: CGFloat
  package let target: ScrollTarget?
  let driver: ScrollDriver
  let point: CGPoint
  package let assembler = FrameAssembler()
  var panel: Panel?
  var border: ScrollRegionBorder?
  let inputMonitor = ScrollInputMonitor()
  package var task: Task<Void, Never>?
  package var run: ScrollRun
  var stepPlanner: ScrollStepPlanner
  var shouldActivateTarget = false
  private var promptingPermission = false
  var frameCount = 0
  @Published var preview: NSImage?
  @Published var info = ""
  @Published var stitchedHeight = 0
  @Published var frames = 0
  @Published package var hint = ""
  @Published package var paused = false
  @Published var warning = false
  @Published package var canUndo = false
  @Published var undoCount = 0
  @Published package var ready = false
  @Published package var automatic: Bool
  @Published var collapsed = false
  @Published var shortcutsActive = false

  package init(
    display: NSScreen, rect: CGRect, driver: ScrollDriver = .system,
    environment: AppEnvironment = .current
  ) {
    self.environment = environment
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

  package func present() {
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
    shortcutsActive = inputMonitor.interceptsKeys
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

  package var manualHint: String {
    tr("scroll.scroll_down_smoothly_in")
  }

  var heightRatioLabel: String? {
    guard stitchedHeight > 0, rect.height > 0 else { return nil }
    let ratio = Double(stitchedHeight) / Double(rect.height)
    guard ratio >= 1.15 else { return nil }
    return String(format: "%.1f×", ratio)
  }

  func updateBorderColor() {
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
        shortcutsActive = inputMonitor.interceptsKeys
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
      shortcutsActive = false
      border?.setVisible(false)
      panel?.orderOut(nil)
    }

    let tookAction = driver.promptPermission(access)

    if wasPresented, panel != nil {
      border?.setVisible(true)
      panel?.orderFrontRegardless()
      inputMonitor.start(for: self)
      shortcutsActive = inputMonitor.interceptsKeys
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
          tr("scroll.relaunch_the_app_to"))
      } else {
        pause(
          tr("scroll.after_granting_access_refocus"))
      }
    } else if wasPaused {
      pause(
        tr("scroll.permission_is_required_for", section))
    } else {
      let manualFallbackHint = tr("scroll.not_granted_continuing_manual", section)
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
      pause(
        shortcutsActive ? tr("scroll.paused_press_space_or") : tr("scroll.paused_click_resume"))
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
    hint = tr("scroll.manual_scroll_detected_switched")
  }

}

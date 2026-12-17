import AppKit
import SwiftUI

/// Keep the press and latest point while ScreenCaptureKit prepares the editor.
/// Quartz uses a top-left origin; screen frames and editor pixels are bottom-left.
@MainActor package final class CaptureDrag {
  let display: CGDirectDisplayID
  let frame: CGRect
  let anchor: CGPoint
  private(set) var point: CGPoint
  private(set) var started = false
  private(set) var finished = false
  weak var editor: Editor?

  init(display: CGDirectDisplayID, frame: CGRect, anchor: CGPoint) {
    self.display = display
    self.frame = frame
    self.anchor = anchor
    point = anchor
  }

  nonisolated static func desktopPoint(_ quartz: CGPoint, mainTop: CGFloat) -> CGPoint {
    CGPoint(x: quartz.x, y: mainTop - quartz.y)
  }

  func update(_ location: CGPoint, released: Bool) -> Bool {
    guard !finished else { return false }
    point = CGPoint(
      x: min(frame.maxX, max(frame.minX, location.x)),
      y: min(frame.maxY, max(frame.minY, location.y)))
    finished = released
    let begin = !started && point.distance(anchor) >= 3
    if begin { started = true }
    if let editor { present(in: editor) }
    return begin
  }

  func present(in editor: Editor) {
    self.editor = editor
    func local(_ p: CGPoint) -> CGPoint {
      CGPoint(
        x: ((p.x - frame.minX) * editor.scale).rounded(),
        y: ((p.y - frame.minY) * editor.scale).rounded())
    }
    let a = local(anchor)
    let b = local(point)
    editor.initial = finished ? nil : .zero
    editor.start = a
    editor.cursor = b
    let rect = Annotation(tool: .move, points: [a, b]).box.intersection(editor.full)
    editor.selection = rect.isEmpty ? nil : rect
    editor.needsDisplay = true
  }
}

@MainActor package final class SuperCapture {
  nonisolated static let options: [(String, CGEventFlags)] = [
    ("⌥⇧", [.maskAlternate, .maskShift]), ("⌃⌥", [.maskControl, .maskAlternate]),
    ("⇧⌘", [.maskShift, .maskCommand]), ("⌥", .maskAlternate), ("⌃", .maskControl),
    ("⌘", .maskCommand), ("⇧", .maskShift),
  ]
  nonisolated static func matches(_ flags: CGEventFlags, option: String) -> Bool {
    guard let match = options.first(where: { $0.0 == option }) else { return false }
    return flags.intersection([.maskAlternate, .maskShift, .maskCommand, .maskControl]) == match.1
  }

  private let environment: AppEnvironment
  private let beginDrag: @MainActor (CaptureDrag) -> Void
  private var tap: CFMachPort?
  private var drag: CaptureDrag?
  package var installed: Bool { tap != nil }

  init(environment: AppEnvironment = .current, beginDrag: (@MainActor (CaptureDrag) -> Void)? = nil) {
    self.environment = environment
    self.beginDrag = beginDrag ?? { environment.agent.begin(.drag($0)) }
  }

  package func install() {
    if let tap { CFMachPortInvalidate(tap) }
    tap = nil
    if let drag { _ = drag.update(drag.point, released: true) }
    drag = nil
    guard environment.preferences.bool(forKey: "superCapture"),
      PrivacyPane.canInterceptEvents(preferences: environment.preferences),
      CGPreflightScreenCaptureAccess()
    else { return }
    let mask = [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp].reduce(CGEventMask(0)) {
      $0 | (CGEventMask(1) << $1.rawValue)
    }
    guard
      let port = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask,
        callback: { _, type, event, userInfo in
          guard let userInfo else { return Unmanaged.passUnretained(event) }
          let flags = event.flags
          let location = event.location
          let owner = Unmanaged<SuperCapture>.fromOpaque(userInfo).takeUnretainedValue()
          let consumed = MainActor.assumeIsolated {
            owner.handle(type, flags: flags, location: location)
          }
          return consumed ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
      let source = CFMachPortCreateRunLoopSource(nil, port, 0)
    else { return }
    tap = port
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: port, enable: true)
  }

  func handle(_ type: CGEventType, flags: CGEventFlags, location: CGPoint) -> Bool {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let drag { _ = drag.update(drag.point, released: true) }
      drag = nil
      if let tap, type == .tapDisabledByTimeout { CGEvent.tapEnable(tap: tap, enable: true) }
      return false
    }
    let prefs = environment.preferences
    let agent = environment.agent
    if type == .leftMouseDown {
      drag = nil
      guard Self.matches(flags, option: prefs.string(forKey: "superModifier") ?? "⌥⇧"),
        !agent.busy, agent.panels.isEmpty, agent.interactive == nil, agent.scrolling == nil,
        NSApp.modalWindow == nil, CGPreflightScreenCaptureAccess(),
        !(prefs.stringArray(forKey: "excludedApps") ?? []).contains(
          NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")
      else { return false }
    } else if drag == nil {
      return false
    }
    guard let top = NSScreen.screens.first?.frame.maxY else { return false }
    let p = CaptureDrag.desktopPoint(location, mainTop: top)
    if type == .leftMouseDown {
      guard let screen = NSScreen.screens.first(where: { $0.frame.contains(p) }) else {
        return false
      }
      drag = CaptureDrag(display: screen.displayID, frame: screen.frame, anchor: p)
    } else if let drag {
      if drag.update(p, released: type == .leftMouseUp) {
        beginDrag(drag)
      }
      if type == .leftMouseUp { self.drag = nil }
    }
    return true
  }
}

struct SuperCaptureOptions: View {
  let environment: AppEnvironment
  @AppStorage("superCapture") private var enabled = false
  @AppStorage("superModifier") private var modifier = "⌥⇧"
  @State private var ready: Bool
  init(environment: AppEnvironment = .current) {
    self.environment = environment
    _ready = State(initialValue: environment.agent.superCapture.installed)
  }
  private func apply() {
    environment.agent.superCapture.install()
    ready = environment.agent.superCapture.installed
  }
  var body: some View {
    Toggle(tr("supercapture.super_capture"), isOn: $enabled)
      .onChange(of: enabled) { apply() }
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
        if enabled && !ready { apply() }
      }
    Picker(tr("supercapture.hold_and_drag"), selection: $modifier) {
      ForEach(SuperCapture.options, id: \.0) { Text($0.0).tag($0.0) }
    }.pickerStyle(.segmented).disabled(!enabled)
    Text(
      tr("supercapture.hold_the_modifier_and")
    ).settingsNote()
    if enabled && !ready {
      let accessSection = PrivacyPane.accessibility.section
      Text(
        tr("supercapture.not_active_allow_screen", accessSection)
      ).settingsNote()
      HStack {
        Button(tr("supercapture.screen_recording")) { PrivacyPane.screen.open() }
        Button(accessSection) {
          PrivacyPane.requestEventAccess(preferences: environment.preferences)
        }
        Button(tr("history.retry")) { apply() }
      }
    }
  }
}

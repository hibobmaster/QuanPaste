import AppKit
import SwiftUI

/// Keep the press and latest point while ScreenCaptureKit prepares the editor.
/// Quartz uses a top-left origin; screen frames and editor pixels are bottom-left.
@MainActor final class CaptureDrag {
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

@MainActor final class SuperCapture {
  nonisolated static let options: [(String, CGEventFlags)] = [
    ("⌥⇧", [.maskAlternate, .maskShift]), ("⌃⌥", [.maskControl, .maskAlternate]),
    ("⇧⌘", [.maskShift, .maskCommand]), ("⌥", .maskAlternate), ("⌃", .maskControl),
    ("⌘", .maskCommand), ("⇧", .maskShift),
  ]
  nonisolated static func matches(_ flags: CGEventFlags, option: String) -> Bool {
    guard let match = options.first(where: { $0.0 == option }) else { return false }
    return flags.intersection([.maskAlternate, .maskShift, .maskCommand, .maskControl]) == match.1
  }

  private var tap: CFMachPort?
  private var drag: CaptureDrag?
  var installed: Bool { tap != nil }

  func install() {
    if let tap { CFMachPortInvalidate(tap) }
    tap = nil
    if let drag { _ = drag.update(drag.point, released: true) }
    drag = nil
    guard defaults.bool(forKey: "superCapture"), AXIsProcessTrusted(),
      CGPreflightScreenCaptureAccess()
    else { return }
    let mask = [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp].reduce(CGEventMask(0)) {
      $0 | (CGEventMask(1) << $1.rawValue)
    }
    guard
      let port = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask,
        callback: { _, type, event, _ in
          let flags = event.flags
          let location = event.location
          let consumed = MainActor.assumeIsolated {
            app.superCapture.handle(type, flags: flags, location: location)
          }
          return consumed ? nil : Unmanaged.passUnretained(event)
        }, userInfo: nil),
      let source = CFMachPortCreateRunLoopSource(nil, port, 0)
    else { return }
    tap = port
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: port, enable: true)
  }

  private func handle(_ type: CGEventType, flags: CGEventFlags, location: CGPoint) -> Bool {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let drag { _ = drag.update(drag.point, released: true) }
      drag = nil
      if let tap, type == .tapDisabledByTimeout { CGEvent.tapEnable(tap: tap, enable: true) }
      return false
    }
    if type == .leftMouseDown {
      drag = nil
      guard Self.matches(flags, option: defaults.string(forKey: "superModifier") ?? "⌥⇧"),
        !app.busy, app.panels.isEmpty, app.interactive == nil, app.scrolling == nil,
        NSApp.modalWindow == nil, CGPreflightScreenCaptureAccess(),
        !(defaults.stringArray(forKey: "excludedApps") ?? []).contains(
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
        app.begin(.drag(drag))
      }
      if type == .leftMouseUp { self.drag = nil }
    }
    return true
  }
}

struct SuperCaptureOptions: View {
  @AppStorage("superCapture") private var enabled = false
  @AppStorage("superModifier") private var modifier = "⌥⇧"
  @State private var ready = app.superCapture.installed
  private func apply() {
    app.superCapture.install()
    ready = app.superCapture.installed
  }
  var body: some View {
    Toggle(tr("超级截屏", "超級截圖", "Super capture"), isOn: $enabled)
      .onChange(of: enabled) { apply() }
    Picker(tr("按住并拖动左键", "按住並拖曳左鍵", "Hold and drag"), selection: $modifier) {
      ForEach(SuperCapture.options, id: \.0) { Text($0.0).tag($0.0) }
    }.pickerStyle(.segmented).disabled(!enabled)
    Text(
      tr(
        "按住修饰键直接拖选，松开鼠标进入编辑。该组合会占用左键单击与拖动。忽略列表中的应用除外。",
        "按住變更鍵直接拖曳選取，放開滑鼠進入編輯。該組合會佔用左鍵點按與拖曳，忽略列表中的 App 除外。",
        "Hold the modifier and drag to select. Release to edit. This reserves modified clicks and drags except in excluded apps."
      )
    ).settingsNote()
    if enabled && !ready {
      let accessSection = PrivacyPane.accessibility.section
      Text(
        tr(
          "未启用，请允许录屏与\(accessSection)后重试。", "尚未啟用，請允許螢幕錄製與\(accessSection)後重試。",
          "Not active. Allow screen recording and \(accessSection), then retry.")
      ).settingsNote()
      HStack {
        Button(tr("录屏", "螢幕錄製", "Screen Recording")) { PrivacyPane.screen.open() }
        Button(accessSection) { PrivacyPane.accessibility.open() }
        Button(tr("重试", "重試", "Retry")) { apply() }
      }
    }
  }
}

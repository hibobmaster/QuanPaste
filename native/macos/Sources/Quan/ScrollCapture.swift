import AppKit
import ScreenCaptureKit
import SwiftUI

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
        let location = w[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: location), !rect.isEmpty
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
  static func activeWindow(
    for pid: pid_t, windows: [Self], focusedFrame: () -> CGRect?
  ) -> Self? {
    let owned = windows.filter { $0.pid == pid }
    guard let front = owned.first else { return nil }
    // AppKit can overlay a toolbar on the document. Chromium can also
    // place tabs and the address bar in adjacent layer-zero windows above
    // it. Require an exact AX match and an unbroken stack of top bars.
    guard owned.count > 1, front.bounds.minX == owned[1].bounds.minX,
      front.bounds.width == owned[1].bounds.width, let frame = focusedFrame(),
      let index = owned.firstIndex(where: { $0.bounds == frame }), index > 0
    else { return front }
    var top = frame.minY
    for bar in owned[..<index].map(\.bounds).sorted(by: { $0.maxY > $1.maxY }) {
      guard bar.minX == frame.minX, bar.width == frame.width, bar.minY <= frame.minY,
        bar.maxY >= top, bar.maxY <= frame.midY, bar.height < frame.height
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
    AXIsProcessTrusted() && CGPreflightPostEventAccess()
      && isFocused(
        point, front: NSWorkspace.shared.frontmostApplication?.processIdentifier,
        windows: Self.ordered(), focusedFrame: { AXUIElement.focusedFrame(for: pid) })
  }
  func wheelEvent(_ distance: Int32, to point: CGPoint, hitWindow: Int) -> CGEvent? {
    guard distance > 0, bounds.contains(point), window != kCGNullWindowID,
      hitWindow == Int(window),
      let event = CGEvent(
        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -distance, wheel2: 0,
        wheel3: 0)
    else { return nil }
    event.location = point
    event.flags = []
    event.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(pid))
    return event
  }
  @MainActor func send(_ distance: Int32, to point: CGPoint) -> Bool {
    guard canScroll(point), let top = NSScreen.screens.first?.frame.maxY else { return false }
    // Account for popovers, floating panels and our own controls, which are
    // outside the normal-window list. Test the actual delivery point last.
    let hit = NSWindow.windowNumber(
      at: CGPoint(x: point.x, y: top - point.y), belowWindowWithWindowNumber: 0)
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      let event = wheelEvent(distance, to: point, hitWindow: hit)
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
  static let system = Self(
    available: { $0.canScroll($1) }, advance: { $0.send($2, to: $1) })
  @MainActor func send(_ target: ScrollTarget?, to point: CGPoint, distance: Int32) -> Bool {
    guard let target, distance > 0 else { return false }
    return advance(target, point, distance)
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

actor FrameAssembler {
  var stitch: VerticalStitcher?
  func start(_ image: CGImage) -> Bool {
    stitch = VerticalStitcher(image)
    return stitch != nil
  }
  func append(_ image: CGImage) -> VerticalStitcher.Outcome { stitch?.append(image) ?? .uncertain }
  func undo() { stitch?.undo() }
  func result() -> CGImage? { stitch?.image() }
  func preview() -> (CGImage?, Int, Int, Bool) {
    (
      stitch?.image(previewHeight: 180), stitch?.height ?? 0, stitch?.count ?? 0,
      stitch?.canUndo ?? false
    )
  }
}

@MainActor final class ScrollController: ObservableObject {
  let display: NSScreen
  let rect: CGRect
  let scale: CGFloat
  let target: ScrollTarget?
  private let driver: ScrollDriver
  let point: CGPoint
  let assembler = FrameAssembler()
  var panel: Panel?
  var task: Task<Void, Never>?
  var run: ScrollRun
  private var frameCount = 0
  @Published var preview: NSImage?
  @Published var info = ""
  @Published var hint = ""
  @Published var paused = false
  @Published var canUndo = false
  @Published var ready = false
  @Published var automatic: Bool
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
  }
  func present() {
    let f = display.visibleFrame
    let x = point.x > f.midX ? f.minX + 16 : f.maxX - 226
    let p = Panel(CGRect(x: x, y: f.midY - 181, width: 210, height: 362))
    p.level = .screenSaver
    p.isMovableByWindowBackground = true
    p.contentView = NSHostingView(rootView: ScrollControls(model: self))
    p.orderFrontRegardless()
    panel = p
    start()
  }
  var manualHint: String {
    tr("请在选区内缓慢向下滚动", "Scroll down slowly in the selected area")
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
  func start() {
    task?.cancel()
    paused = false
    hint = automatic ? tr("准备自动滚动", "Preparing to scroll") : manualHint
    run = ScrollRun(automatic: automatic, accepted: max(0, frameCount - 1))
    task = Task { @MainActor in
      do {
        let content = try await SCShareableContent.excludingDesktopWindows(
          false, onScreenWindowsOnly: true)
        if !ready {
          let first = try await snapshot(content)
          try Task.checkCancellation()
          guard await assembler.start(first) else { throw CocoaError(.fileReadTooLarge) }
          await update()
          ready = true
        }
        while !Task.isCancelled {
          if automatic {
            guard driver.send(target, to: point, distance: Int32(rect.height / scale * 0.45)) else {
              automatic = false
              run.automatic = false
              hint = tr("请切换到目标窗口并手动滚动", "Focus the target and scroll manually")
              continue
            }
            hint = tr("自动向下滚动中…", "Scrolling down…")
          }
          try await Task.sleep(for: .milliseconds(automatic ? 320 : 170))
          guard let frame = try await stableFrame(content) else {
            if automatic {
              automatic = false
              run.automatic = false
              hint = tr("画面仍在变化，改为手动滚动", "Animation detected. Scroll manually.")
            }
            continue
          }
          if automatic, let target, !driver.available(target, point) {
            automatic = false
            pause(tr("目标已失去焦点，请恢复窗口后继续", "Target lost focus. Refocus it to resume."))
            return
          }
          let outcome = await assembler.append(frame)
          try Task.checkCancellation()
          switch run.consume(outcome) {
          case .preview:
            if !automatic { hint = manualHint }
            await update()
          case .wait: break
          case .manual:
            automatic = false
            hint = tr("没有位移，请手动滚动", "No movement. Scroll manually.")
          case .pause:
            automatic = false
            pause(tr("未能对齐，请向回滚动一些再继续", "No overlap. Scroll back slightly, then resume."))
            return
          case .limit:
            finish(limit: true)
            return
          case .finish:
            finish()
            return
          }
        }
      } catch is CancellationError {} catch {
        guard !Task.isCancelled else { return }
        pause(tr("目标窗口已改变或采集失败，请恢复后重试", "Restore the target window and retry."))
      }
    }
  }
  func stableFrame(_ content: SCShareableContent) async throws -> CGImage? {
    var previous = try await snapshot(content)
    for _ in 0..<(automatic ? 7 : 2) {
      try await Task.sleep(for: .milliseconds(80))
      let frame = try await snapshot(content)
      try Task.checkCancellation()
      let stable = await Task.detached(priority: .userInitiated) { [previous] in
        guard let a = ScanLines(previous), let b = ScanLines(frame) else { return false }
        return a.unchanged(b)
      }.value
      try Task.checkCancellation()
      if stable { return frame }
      previous = frame
    }
    return nil
  }
  func update() async {
    let (thumb, h, n, undo) = await assembler.preview()
    preview = thumb.map { NSImage(cgImage: $0, size: .zero) }
    info = "\(Int(rect.width)) × \(h) · \(n)"
    frameCount = n
    canUndo = undo
  }
  func pause(_ message: String) {
    task?.cancel()
    paused = true
    hint = message
  }
  func undo() {
    pause(tr("已暂停，回滚页面后继续", "Paused. Scroll back before resuming."))
    task = Task {
      await assembler.undo()
      await update()
    }
  }
  func close(preserveRequest: Bool = false) {
    if !preserveRequest { app.complete(CommandReply(error: CommandFailure.cancelled)) }
    task?.cancel()
    task = nil
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
    app.scrolling = nil
    app.busy = false
  }
  func finish(limit: Bool = false) {
    task?.cancel()
    ready = false
    task = Task {
      let result = await assembler.result()
      guard !Task.isCancelled else { return }
      close(preserveRequest: true)
      guard let result else {
        app.complete(CommandReply(error: CommandFailure.failed))
        alert(tr("拼接失败", "Stitching failed"))
        return
      }
      if limit { alert(tr("达到尺寸上限，保留已拼接部分。", "Size limit reached. Keeping accepted frames.")) }
      app.edit(ImageDocument(source: result, scale: scale), on: display)
    }
  }
}

struct ScrollControls: View {
  @ObservedObject var model: ScrollController
  var body: some View {
    VStack(spacing: 8) {
      Text(tr("滚动长截图", "Scrolling capture")).font(.headline)
      Text(model.info).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
      Group {
        if let preview = model.preview {
          Image(nsImage: preview).resizable().scaledToFit()
        } else {
          ProgressView().controlSize(.small)
        }
      }.frame(width: 174, height: 160)
      Text(model.hint).font(.caption).multilineTextAlignment(.center).frame(height: 35)
      HStack {
        Button(model.paused ? tr("继续", "Resume") : tr("暂停", "Pause")) {
          if model.paused { model.start() } else { model.pause(tr("已暂停", "Paused")) }
        }
        Button(model.automatic ? tr("手动", "Manual") : tr("自动", "Auto")) {
          model.automatic.toggle()
          model.start()
        }
        Button {
          model.undo()
        } label: {
          Image(systemName: "arrow.uturn.backward")
        }.disabled(!model.canUndo)
      }.controlSize(.small)
      HStack {
        Button(tr("取消", "Cancel")) { model.close() }.keyboardShortcut(.cancelAction)
        Button(tr("完成", "Finish")) { model.finish() }.disabled(!model.ready).keyboardShortcut(
          .defaultAction)
      }
    }.padding(12).frame(width: 210, height: 362)
  }
}

extension Editor {
  func startScroll() {
    guard let id = displayID, let display = NSScreen.screens.first(where: { $0.displayID == id }),
      let rect = selection?.integral.intersection(full), rect.width >= 64, rect.height >= 80
    else {
      alert(tr("请先在屏幕上选择至少 64 × 80 像素的窗口内容。", "Select at least 64 × 80 pixels of window content."))
      return
    }
    guard marks.isEmpty, board == .original else {
      alert(tr("请在添加标注前启动滚动截图。", "Start scrolling before adding annotations."))
      return
    }
    let model = ScrollController(display: display, rect: rect)
    guard model.target != nil else {
      alert(tr("未找到可滚动窗口，请框选目标窗口内部的内容。", "No target window found. Select content inside a window."))
      return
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

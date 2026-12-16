import AppKit
import Quan

private struct FixtureLayout {
  let frame: CGRect
  let scale: CGFloat
  let region: CGRect
  let step: Int
  var width: Int { Int(region.width) }
  var height: Int { Int(region.height) }
  var total: Int { height + 3 * step }
  var top: Int { Int(28 * scale) }
  var bottom: Int { Int(18 * scale) }
  @MainActor init(_ screen: NSScreen) {
    let f = screen.visibleFrame
    let rect = CGRect(x: f.minX + 24, y: f.maxY - 390, width: min(560, f.width - 96), height: 348)
      .integral
    frame = rect
    let s = screen.backingScaleFactor
    scale = s
    region = rect.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
      .applying(CGAffineTransform(scaleX: s, y: s))
    step = Int(floor(rect.height * 0.45) * s)
  }
  @MainActor func page() throws -> VerificationPage {
    try VerificationPage(width: width, height: total, density: scale)
  }
}

private final class FixtureWindow: NSWindow {
  override var canBecomeKey: Bool { true }
}
private final class ScrollFixture: NSView {
  let layout: FixtureLayout
  let page: VerificationPage
  private var offset = 0
  init(_ layout: FixtureLayout) throws {
    self.layout = layout
    page = try layout.page()
    super.init(frame: CGRect(origin: .zero, size: layout.frame.size))
  }
  required init?(coder: NSCoder) { fatalError() }
  func move(_ pixels: Int) {
    offset = min(max(pixels, 0), layout.total - layout.height)
    needsDisplay = true
  }
  override func draw(_ dirtyRect: NSRect) {
    guard let c = NSGraphicsContext.current?.cgContext,
      let frame = try? page.frame(
        offset, height: layout.height, top: layout.top, bottom: layout.bottom)
    else { return }
    c.interpolationQuality = .none
    c.draw(frame, in: bounds)
  }
  override func scrollWheel(with event: NSEvent) {
    let delta = Int((event.scrollingDeltaY * layout.scale).rounded())
    move(offset - delta)
  }
}

/// Test-only child window. Its input pipe can change *only* its own synthetic
/// content. Real automatic scrolling uses the normal foreground and AX checks.
@MainActor package func runScrollFixture() throws {
  let application = NSApplication.shared
  application.setActivationPolicy(.accessory)
  guard let display = NSScreen.screens.first else { throw WorkflowCheck.Failure("No display") }
  let layout = FixtureLayout(display)
  let view = try ScrollFixture(layout)
  let window = FixtureWindow(
    contentRect: layout.frame, styleMask: .borderless, backing: .buffered, defer: false)
  window.isReleasedWhenClosed = false
  window.hasShadow = false
  window.contentView = view
  window.setFrame(layout.frame, display: true)
  window.makeKeyAndOrderFront(nil)
  application.activate(ignoringOtherApps: true)
  FileHandle.standardInput.readabilityHandler = { input in
    let bytes = input.availableData
    DispatchQueue.main.async {
      guard let position = bytes.last, position <= 3 else {
        NSApp.terminate(nil)
        return
      }
      view.move(Int(position) * layout.step)
    }
  }
  DispatchQueue.main.asyncAfter(deadline: .now() + 70) { NSApp.terminate(nil) }
  withExtendedLifetime(window) { application.run() }
}

extension WorkflowCheck {
  enum ScrollCheck: String {
    case manual = "manual (fixture-driven)"
    case simulated = "automatic loop (simulated input, no event posting)"
    case automatic = "automatic (system events)"
  }
  static func liveScroll(_ mode: ScrollCheck) async throws {
    let automatic = mode != .manual
    guard let display = NSScreen.screens.first else { throw Failure("No display") }
    let layout = FixtureLayout(display)
    let child = Process()
    child.executableURL = Bundle.main.executableURL
    child.arguments = ["--scroll-fixture"]
    let pipe = Pipe()
    child.standardInput = pipe
    try child.run()
    let env = AppEnvironment.current
    let app = env.agent
    defer {
      try? pipe.fileHandleForWriting.close()
      if child.isRunning { child.terminate() }
      app.scrolling?.close()
      app.end()
    }
    let center = CGPoint(x: layout.frame.midX, y: display.frame.maxY - layout.frame.midY)
    try await wait("Test page") {
      guard child.isRunning else { throw Failure("Test window exited") }
      return ScrollTarget.at(center)?.pid == child.processIdentifier
    }
    try await Task.sleep(for: .milliseconds(350))
    if mode == .automatic {
      try await wait("Foreground test window") {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == child.processIdentifier
      }
    }
    await app.capture(
      false, measuring: mode != .automatic, start: .active(child.processIdentifier))
    let target = app.panels.compactMap { $0.contentView as? Editor }.first {
      $0.displayID == display.displayID
    }
    guard let target, target.selection == layout.region else {
      throw Failure("Active window selection")
    }
    if mode != .automatic { app.end() }
    var advances = 0
    let controlled = ScrollDriver(
      available: { target, point in
        child.isRunning && target.pid == child.processIdentifier && ScrollTarget.at(point) == target
      },
      advance: { target, point, distance in
        guard child.isRunning, target.pid == child.processIdentifier,
          ScrollTarget.at(point) == target,
          Int(CGFloat(distance) * layout.scale) == layout.step
        else { return false }
        advances += 1
        do {
          try pipe.fileHandleForWriting.write(contentsOf: Data([UInt8(min(3, advances))]))
          return true
        } catch { return false }
      })
    let model: ScrollController
    if mode == .automatic {
      // Present the real selection overlay before handing off, so the test
      // catches an outgoing panel intercepting the very first wheel event.
      try require(target.window?.isVisible == true, "Selection overlay")
      try await Task.sleep(for: .milliseconds(150))
      guard child.isRunning, ScrollTarget.at(center)?.pid == child.processIdentifier else {
        throw Failure("Test target is no longer visible")
      }
      target.startScroll()
      guard let session = app.scrolling else { throw Failure("Scroll handoff") }
      model = session
    } else {
      model = ScrollController(
        display: display, rect: layout.region, driver: mode == .simulated ? controlled : .system,
        environment: env)
      if mode == .manual, !AXIsProcessTrusted() || !CGPreflightPostEventAccess() {
        try require(!model.automatic, "Manual fallback")
      }
      if mode == .manual { model.automatic = false }
      app.scrolling = model
      app.busy = true
      model.present()
    }
    try require(model.target?.pid == child.processIdentifier, "Wrong test target")
    if automatic { try require(model.automatic, "Automatic permission or focus") }
    try await wait("First frame") {
      if model.paused { throw Failure(model.hint) }
      return model.ready
    }
    if !automatic {
      func move(_ index: UInt8) async throws {
        try pipe.fileHandleForWriting.write(contentsOf: Data([index]))
        try await wait("Manual frame \(index)") {
          if model.paused { throw Failure(model.hint) }
          let info = await model.assembler.preview()
          return info.1 == layout.height + Int(index) * layout.step
        }
      }
      try await move(1)
      try await move(2)
      model.undo()
      await model.task?.value
      try require(model.paused, "Scroll undo must pause capture")
      try pipe.fileHandleForWriting.write(contentsOf: Data([1]))
      try await Task.sleep(for: .milliseconds(200))
      model.start()
      try require(!model.paused && model.hint == model.manualHint, "Resume must clear stale hints")
      try await move(2)
      try await move(3)
      model.finish()
    }
    try await wait("Return to editor") {
      if model.paused || (automatic && !model.automatic) { throw Failure(model.hint) }
      return !app.panels.isEmpty
    }
    if automatic {
      try require(
        model.run.accepted == 3 && model.run.repeats == 3,
        "Automatic frame count and bottom detection")
      if mode == .simulated { try require(advances == 6, "Automatic request count") }
    }
    guard let editor = app.panels.first?.contentView as? Editor,
      let result = editor.crop(), result.width == layout.width, result.height == layout.total,
      let a = ScanLines(result),
      let b = try ScanLines(
        layout.page().frame(0, height: layout.total, top: layout.top, bottom: layout.bottom))
    else { throw Failure("Captured dimensions") }
    let mean =
      Double(zip(a.bytes, b.bytes).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) })
      / Double(a.bytes.count)
    try require(mean < 3, "Screen sample mismatch \(mean)")
    print(
      "PASS live", mode.rawValue, "scroll", result.width, "x",
      result.height, "mean grayscale error", mean)
  }
}

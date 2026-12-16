import AppKit
import Quan

// Only used by packaging/macos/verify-live-scroll.sh. The receiver is a
// separate application that receives the wheel events in an NSScrollView.
extension WorkflowCheck {
  enum NativeMode: String { case auto, toolbar, split, stall, focus, cover }

  static func nativeScroll(_ pid: pid_t, _ mode: NativeMode) async throws {
    guard CGPreflightScreenCaptureAccess(), AXIsProcessTrusted(), CGPreflightPostEventAccess()
    else { throw Failure("Screen recording, Accessibility and event access are required") }
    guard let receiver = NSRunningApplication(processIdentifier: pid),
      receiver.bundleIdentifier == "\(AppIdentity.baseBundleIdentifier).test.QPScrollReceiver",
      let screen = NSScreen.screens.first
    else { throw Failure("Missing native scroll fixture") }
    let scale = screen.backingScaleFactor
    let bounds = CGRect(
      x: screen.visibleFrame.minX + 28, y: screen.frame.maxY - screen.visibleFrame.maxY + 24,
      width: 620, height: 472)
    let center = bounds.center
    try await wait("Native scroll window") {
      guard !receiver.isTerminated else { throw Failure("Receiver quit") }
      guard let t = ScrollTarget.at(center), t.pid == pid, t.bounds == bounds else { return false }
      return t.canScroll(center)
    }
    if mode == .toolbar || mode == .split {
      let owned = ScrollTarget.ordered().filter { $0.pid == pid }
      let bars = owned.prefix { $0.bounds != bounds }
      try require(
        bars.count == (mode == .toolbar ? 1 : 3)
          && bars.allSatisfy { $0.bounds.width == bounds.width && $0.bounds.height <= 28 }
          && AXUIElement.focusedFrame(for: pid) == bounds, "Separate toolbar and focused document")
    }
    let app = AppEnvironment.current.agent
    defer {
      app.scrolling?.close()
      app.end()
    }
    await app.capture(false, measuring: false, start: .active(pid))
    guard
      let editor = app.panels.compactMap({ $0.contentView as? Editor }).first(where: {
        $0.displayID == screen.displayID
      }), let rect = editor.selection, rect.size == CGSize(width: 620 * scale, height: 472 * scale)
    else { throw Failure("Native scroll selection") }
    if mode == .auto { try await checkAXHierarchy(editor, rect: rect, scale: scale) }
    guard !receiver.isTerminated, let target = ScrollTarget.at(center), target.pid == pid,
      target.canScroll(center), target.bounds == bounds
    else { throw Failure("Native target changed") }
    editor.startScroll()
    guard let model = app.scrolling, model.target == target, model.automatic else {
      throw Failure("Unfocused native target")
    }
    try await wait("Native first frame") {
      if model.paused || !model.automatic { throw Failure(model.hint) }
      return model.ready
    }
    switch mode {
    case .auto, .toolbar, .split:
      try await wait("Auto-scroll to editor") {
        if model.paused || !model.automatic { throw Failure(model.hint) }
        return !app.panels.isEmpty
      }
      guard model.run.accepted == 6, model.run.repeats == 3,
        let result = (app.panels.first?.contentView as? Editor)?.crop(),
        result.width == Int(620 * scale), result.height == Int(1672 * scale)
      else { throw Failure("Native event sequence or image dimensions") }
      // Verify the unique width of each colored bar instead of depending on OCR.
      let bitmap = NSBitmapImageRep(cgImage: result)
      for i in 0..<40 {
        let end = 360 + i * 53 % 211
        let y = 44 + 40 * i + 20
        func white(_ x: Int) -> Bool {
          guard
            let c = bitmap.colorAt(x: Int(CGFloat(x) * scale), y: Int(CGFloat(y) * scale))?
              .usingColorSpace(.sRGB)
          else { return false }
          return c.redComponent > 0.94 && c.greenComponent > 0.94 && c.blueComponent > 0.94
        }
        try require(!white(end - 2) && white(end + 2), "Incorrect native row \(i + 1)")
      }
      print("PASS native", mode.rawValue, result.width, "x", result.height, "40 rows")
    case .stall:
      try await wait("Automatic to manual") { !model.automatic }
      try require(model.run.repeats == 3 && !model.paused && !model.canUndo, "Manual fallback")
      try await Task.sleep(for: .milliseconds(900))
      try require(!model.automatic && model.run.accepted == 0, "Unexpected automatic retry")
      print("PASS native stall")
    case .focus, .cover:
      // Keep the receiver visible. Shift the foreground application or cover
      // just its center with a real floating window after the first event.
      let blocker: NSWindow
      if mode == .focus {
        let w = NSWindow(
          contentRect: CGRect(x: screen.visibleFrame.maxX - 260, y: 170, width: 220, height: 110),
          styleMask: .titled, backing: .buffered, defer: false)
        w.title = "QuanPaste focus test"
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        blocker = w
      } else {
        let panel = Panel(
          CGRect(
            x: center.x - 60, y: screen.frame.maxY - center.y - 60, width: 120, height: 120))
        panel.orderFrontRegardless()
        blocker = panel
      }
      defer { blocker.orderOut(nil) }
      try await wait("Stop on focus change or obstruction") { model.paused || !model.automatic }
      try require(
        (NSWorkspace.shared.frontmostApplication?.processIdentifier == pid) == (mode == .cover),
        "Unexpected foreground application")
      try await Task.sleep(for: .milliseconds(900))
      try require(!model.automatic, "Unexpected automatic restart")
      print("PASS native", mode.rawValue)
    }
  }

  static func checkAXHierarchy(_ editor: Editor, rect: CGRect, scale: CGFloat) async throws {
    // AppKit can deliver the panel's initial mouseEntered after edge detection
    // completes. Keep the scripted hit point fixed while the AX reply is in flight.
    let areas = editor.trackingAreas
    let window = editor.window
    let moved = window?.acceptsMouseMovedEvents ?? false
    window?.acceptsMouseMovedEvents = false
    areas.forEach { editor.removeTrackingArea($0) }
    defer {
      areas.forEach { editor.addTrackingArea($0) }
      window?.acceptsMouseMovedEvents = moved
    }
    try await wait("Initial edge analysis") { editor.edges != nil }
    editor.edges = nil  // Isolate the Accessibility candidates from image edges.
    editor.selection = nil
    editor.cursor = CGPoint(x: rect.minX + 552 * scale, y: rect.minY + 450 * scale)
    editor.detect(immediateAX: true)
    let point = editor.cursor
    func isChildButton(_ r: CGRect) -> Bool {
      r.width > 20 * scale && r.width < 120 * scale && r.height < 55 * scale
        && r.contains(editor.cursor)
    }
    try await wait("Accessibility button and parent") {
      try require(editor.cursor == point, "Scripted AX point changed")
      return editor.hover == rect && editor.choices.contains(where: isChildButton)
    }
    guard let button = editor.choices.first(where: isChildButton) else {
      throw Failure("Missing AX child button")
    }
    func tab(back: Bool) throws {
      guard
        let event = NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: back ? .shift : [],
          timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: editor.window?.windowNumber ?? 0,
          context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false,
          keyCode: 48)
      else { throw Failure("Tab key") }
      editor.keyDown(with: event)
    }
    var steps = 0
    while editor.hover != button && steps < editor.choices.count {
      try tab(back: false)
      steps += 1
    }
    try require(editor.hover == button, "Child button via Tab")
    for _ in 0..<steps { try tab(back: true) }
    try require(editor.hover == rect, "Parent window via Shift+Tab")
    editor.selection = rect
    print("PASS native AX window-first, child and reverse selection")
  }
}

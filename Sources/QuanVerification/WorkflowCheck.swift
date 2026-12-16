import AppKit
import Quan
import ScreenCaptureKit

/// Run only on a disposable VerificationScope. The scroll target is a second
/// process so ScreenCaptureKit can exclude all of the real capture panels.
@MainActor package enum WorkflowCheck {
  package struct Failure: LocalizedError {
    package let reason: String
    package init(_ reason: String) { self.reason = reason }
    package var errorDescription: String? { reason }
  }
  static func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw Failure(message) }
  }
  static func wait(_ stage: String, for condition: () async throws -> Bool) async throws {
    for _ in 0..<300 {
      if try await condition() { return }
      try await Task.sleep(for: .milliseconds(50))
    }
    throw Failure("Timeout: " + stage)
  }
  static func run(verifyIntent: IntentVerification?) async throws {
    guard VerificationScope.isIsolated else { throw Failure("Isolation") }
    let options = Array(VerificationLaunchArguments.current.values.dropFirst())
    if options.first == "--scroll-receiver" {
      guard options.count == 3, let pid = pid_t(options[1]),
        let mode = NativeMode(rawValue: options[2])
      else { throw Failure("Expected receiver PID and mode") }
      try await nativeScroll(pid, mode)
      return
    }
    try await verifyEdits()
    try await benchmarkIndex()
    try await verifyAutomation(verifyIntent)
    try benchmarkScroll()
    print(
      "Screen recording", CGPreflightScreenCaptureAccess(), "Accessibility", AXIsProcessTrusted(),
      "event posting", CGPreflightPostEventAccess())
    if CGPreflightScreenCaptureAccess() {
      try await verifyCaptureModes()
      try await liveScroll(.manual)
      try await liveScroll(.simulated)
      if AXIsProcessTrusted() && CGPreflightPostEventAccess() {
        try await verifySuperCapture()
        try await liveScroll(.automatic)
      } else {
        print("SKIP live automatic scroll: accessibility or event posting is unavailable")
      }
    } else {
      print("SKIP live manual and automatic scrolling: screen recording is unavailable")
    }
  }
  static func verifyCaptureModes() async throws {
    let app = AppEnvironment.current.agent
    let defaults = AppEnvironment.current.preferences
    let size = CGSize(width: 401, height: 155)
    defaults.set(true, forKey: "includeCursor")
    defer {
      app.end()
      defaults.removeObject(forKey: "includeCursor")
    }
    await app.capture(false, measuring: true, start: .sized(size))
    func selected() -> Editor? {
      app.panels.compactMap { $0.contentView as? Editor }.first { $0.selection != nil }
    }
    guard let editor = selected(), let rect = editor.selection, let id = editor.displayID else {
      throw Failure("Custom size")
    }
    try require(rect.size == size, "Odd dimensions")
    CaptureRegion(display: id, rect: rect, scale: editor.scale).save()
    let mark = Annotation(tool: .arrow, points: [rect.origin, rect.center])
    editor.marks = [mark]
    let source = editor.image
    editor.refreshScreen()
    try await wait("Refresh") { !app.busy }
    try require(
      editor.image !== source && editor.selection == rect && editor.marks == [mark],
      "Refresh selection and annotations")
    app.end()
    defaults.set(false, forKey: "includeCursor")
    await app.capture(false, measuring: true, start: .previous)
    try require(selected()?.selection == rect && selected()?.displayID == id, "Repeat region")
    app.end()
    let recipe = CaptureRecipe(
      name: "Repeat with arrow", source: .previous, command: "editor.arrow")
    recipe.run()
    try await wait("Repeat with tool") { !app.busy && selected()?.tool == .arrow }
    guard let active = selected(), active.selection == rect else { throw Failure("Recipe region") }
    active.marks = [mark]
    func key(_ type: NSEvent.EventType) throws -> NSEvent {
      guard
        let event = NSEvent.keyEvent(
          with: type, location: .zero, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: active.window?.windowNumber ?? 0, context: nil, characters: "",
          charactersIgnoringModifiers: "", isARepeat: false, keyCode: 96)
      else { throw Failure("F5") }
      return event
    }
    let before = CaptureSession.samples
    active.keyDown(with: try key(.keyDown))
    try await wait("Held F5") { CaptureSession.samples >= before + 3 }
    active.keyUp(with: try key(.keyUp))
    try await wait("Release F5") { !app.busy }
    let stopped = CaptureSession.samples
    try await Task.sleep(for: .milliseconds(450))
    try require(
      stopped == CaptureSession.samples && active.selection == rect && active.marks == [mark],
      "Refresh did not stop or lost edits")
    print(
      "PASS custom size, cursor on/off, refresh, repeat region, recipe and held F5",
      stopped - before, "frames, idle after release")
  }
  static func verifyEdits() async throws {
    let env = AppEnvironment.current
    let app = env.agent
    let defaults = env.preferences
    let store = env.store
    let actionPasteboard = env.pasteboard
    let manager = app.pinManager
    defaults.set(true, forKey: "history")
    defaults.set(10, forKey: "limit")
    defaults.set(true, forKey: "editableHistory")
    manager.enableRestoration(true)
    defer {
      app.end()
      for pin in manager.items { pin.closePin() }
      manager.enableRestoration(false)
    }
    guard let context = RenderPipeline.bitmap(860, 280) else { throw Failure("Canvas") }
    context.setFillColor(CGColor.white)
    context.fill(CGRect(x: 0, y: 0, width: 860, height: 280))
    guard let base = context.makeImage() else { throw Failure("Canvas image") }
    let marks = ["qa@example.test", "QuanPaste 截图 8355"].enumerated().map { i, text in
      Annotation(
        tool: .text, points: [CGPoint(x: 42, y: 40 + i * 140)], text: text,
        style: AnnotationStyle(rgb: 0, fontSize: 43))
    }
    let draft = EditorSession(ImageDocument(source: base, annotations: marks))
    guard let image = draft.rendered() else { throw Failure("Canvas render") }
    let original = UUID().uuidString.lowercased()
    let snap = draft.snapshot(image.pixelBounds, style: .plain)
    try await store.add(image, limit: 10, id: original, snapshot: snap)
    let index = HistoryIndex(store: store)
    let start = CFAbsoluteTimeGetCurrent()
    index.configure(enabled: true)
    while let work = index.task { await work.value }
    try require(try await store.search("example").first?.id == original, "Initial OCR")
    print("OCR and index ms", (CFAbsoluteTimeGetCurrent() - start) * 1000)
    let pin = app.pin(NSImage(cgImage: image, size: .zero))
    pin.sourceID = original
    manager.saveSession()
    guard let old = try await store.editable(original), let editor = app.edit(old.document) else {
      throw Failure("Open editable history")
    }
    editor.sourceID = original
    editor.frameStyle = .plain
    editor.maskSensitive()
    await editor.maskTask?.value
    try require(editor.masked, "Sensitive data localization")
    editor.back(false)
    try require(!editor.masked, "Undo")
    editor.back(true)
    try require(editor.masked, "Redo")
    editor.finish(.copyFile) { _, _, _ in true }
    try await wait("Redaction output") { app.panels.isEmpty && !app.busy }
    guard let revision = try await store.ids().first, revision != original,
      pin.sourceID == revision,
      let copy = actionPasteboard.data(forType: .png),
      let path = actionPasteboard.string(forType: .fileURL), let file = URL(string: path),
      file.isFileURL
    else { throw Failure("Revision/clipboard") }
    try require(try Data(contentsOf: file) == copy, "Clipboard file")
    let baseAfter = try await store.editable(revision)
    try require(
      baseAfter?.metadata.annotations.contains(where: { $0.text.contains("example") }) == false,
      "Document text")
    for file in try await store.documentFiles(original) {
      try require(!FileManager.default.fileExists(atPath: file.path), "Old document")
    }
    manager.disk.sync {}
    try require(try env.pinArchive.load().first?.0.sourceID == revision, "Replaced pin")
    index.schedule()
    while let work = index.task { await work.value }
    for query in ["截图", "8355", "Quan", "图"] {
      try require(try await store.search(query).first?.id == revision, "Search " + query)
    }
    try require(try await store.search("example").isEmpty, "Stale OCR")
    try require(try await !store.index(original, text: "late result"), "Stale revision")
    try await store.trim(0)
    try require(try await store.search("8355").isEmpty, "Trim index")
    print("PASS canvas, OCR, redaction, undo/redo, history, pin recovery, file clipboard")
  }
  static func benchmarkIndex() async throws {
    let root = AppEnvironment.current.dataRoot.appendingPathComponent("index-check")
    let store = Store(root)
    let count = 12
    guard let c = RenderPipeline.bitmap(860, 140) else { throw Failure("Index sample") }
    c.setFillColor(CGColor.white)
    c.fill(CGRect(x: 0, y: 0, width: 860, height: 140))
    guard let base = c.makeImage() else { throw Failure("Index sample") }
    for i in 1...count {
      let mark = Annotation(
        tool: .text, points: [CGPoint(x: 30, y: 38)],
        text: "QuanPaste 截图 8355   \(i)", style: AnnotationStyle(rgb: 0, fontSize: 43))
      guard let img = EditorSession(ImageDocument(source: base, annotations: [mark])).rendered()
      else { throw Failure("Index render") }
      try await store.add(img, limit: count)
    }
    let index = HistoryIndex(store: store)
    let start = ProcessInfo.processInfo.systemUptime
    index.configure(enabled: true)
    while let task = index.task { await task.value }
    let done = ProcessInfo.processInfo.systemUptime
    try require(index.progress.done == count && index.progress.failed == 0, "Background indexing")
    let queries = ["截图", "8355", "Quan", "图", " ｕａｎＰ "]
    for _ in 0..<10 {
      for term in queries {
        let hits = try await store.search(term)
        try require(
          hits.count == count && hits.allSatisfy { $0.snippet != nil }, "Batch search \(term)")
      }
    }
    let searched = ProcessInfo.processInfo.systemUptime
    let db = try HistoryDatabase(root, readOnly: true)
    let trigram = try !db.rows("SELECT name FROM sqlite_master WHERE name='text_search'").isEmpty
    index.configure(enabled: false)
    await index.task?.value
    try require(try await store.search("8355").isEmpty, "Index disabled")
    try require(try await store.ids().count == count, "Search must preserve images")
    print(
      "PASS background index", count, "images ms", (done - start) * 1000, "trigram", trigram,
      "50 searches ms", (searched - done) * 1000)
  }
  static func benchmarkScroll() throws {
    let width = 1280
    let height = 1200
    let step = 535
    let count = 32
    let total = height + count * step
    let page = try VerificationPage(width: width, height: total, density: 2)
    func frame(_ index: Int) throws -> CGImage {
      try page.frame(index * step, height: height, top: 98, bottom: 64)
    }
    guard var stitch = try VerticalStitcher(frame(0)) else { throw Failure("First frame") }
    let start = CFAbsoluteTimeGetCurrent()
    for n in 1...count {
      try autoreleasepool {
        try require(try stitch.append(frame(n)) == .accepted(step), "Alignment at frame \(n)")
        try require(stitch.image(previewHeight: 180) != nil, "Preview")
      }
    }
    let merge = CFAbsoluteTimeGetCurrent()
    guard let result = stitch.image() else { throw Failure("Final stitch") }
    let end = CFAbsoluteTimeGetCurrent()
    try require(result.height == total && result.width == width, "Stitch dimensions")
    guard let a = ScanLines(result),
      let b = try ScanLines(page.frame(0, height: total, top: 98, bottom: 64)), a.bytes == b.bytes
    else {
      throw Failure("Stitch samples")
    }
    print(
      "PASS stitch", width, "x", total, "frames", count + 1, "align+previews ms",
      (merge - start) * 1000, "compose ms", (end - merge) * 1000)
  }
}

extension WorkflowCheck {
  static func verifySuperCapture() async throws {
    guard VerificationScope.isIsolated, let display = NSScreen.screens.first else {
      throw Failure("Isolation")
    }
    let app = AppEnvironment.current.agent
    let defaults = AppEnvironment.current.preferences
    let center = CGPoint(x: display.visibleFrame.minX + 210, y: display.frame.midY)
    let shield = Panel(CGRect(origin: center, size: .zero).insetBy(dx: -180, dy: -130))
    shield.level = .screenSaver
    shield.animationBehavior = .none
    shield.contentView = NSTextField(labelWithString: "QuanPaste • Super capture test")
    shield.orderFrontRegardless()
    defaults.set(true, forKey: "superCapture")
    app.superCapture.install()
    defer {
      defaults.removeObject(forKey: "superCapture")
      app.superCapture.install()
      app.end()
      shield.close()
    }
    try require(app.superCapture.installed, "Modifier drag event tap")
    let a = CGPoint(x: center.x - 90, y: center.y + 60)
    let b = CGPoint(x: center.x + 90, y: center.y - 60)
    try await wait("Modifier test panel") {
      [a, b].allSatisfy {
        NSWindow.windowNumber(at: $0, belowWindowWithWindowNumber: 0) == shield.windowNumber
      }
    }
    // Only post inside the disposable panel. A missed tap cannot click a desktop app.
    for (type, point) in [
      (CGEventType.leftMouseDown, a), (.leftMouseDragged, b), (.leftMouseUp, b),
    ] {
      let location = CGPoint(x: point.x, y: display.frame.maxY - point.y)
      guard
        let event = CGEvent(
          mouseEventSource: nil, mouseType: type, mouseCursorPosition: location, mouseButton: .left)
      else { throw Failure("Mouse event") }
      event.flags = [.maskAlternate, .maskShift]
      event.post(tap: .cgSessionEventTap)
    }
    try await wait("Modifier drag capture") { !app.busy && !app.panels.isEmpty }
    guard app.panels.count == 1, let editor = app.panels.first?.contentView as? Editor else {
      throw Failure("Modifier display")
    }
    let rect = CGRect(
      x: (a.x - display.frame.minX) * editor.scale, y: (b.y - display.frame.minY) * editor.scale,
      width: 180 * editor.scale, height: 120 * editor.scale)
    try require(editor.selection == rect && editor.initial == nil, "Modifier drag region")
    print("PASS modifier drag via Quartz event tap, selection", rect.size)
  }
}

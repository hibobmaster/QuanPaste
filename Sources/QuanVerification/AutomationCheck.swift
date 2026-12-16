import AppKit
import Quan

extension WorkflowCheck {
  /// The client uses the real executable, parser and socket protocol. The
  /// verification channel never launches or connects to a user's instance.
  static func verifyAutomation(_ verifyIntent: IntentVerification?) async throws {
    let env = AppEnvironment.current
    let app = env.agent
    let defaults = env.preferences
    let dataRoot = env.dataRoot
    let pictures = env.picturesPath
    let actionPasteboard = env.pasteboard
    let id = UUID()
    let server = LocalChannel.verification(id)
    let oldPins = Set(app.pinManager.items.map(\.id))
    defer {
      app.end()
      app.channel = nil
      app.pinManager.items.filter { !oldPins.contains($0.id) }.forEach { $0.closePin() }
      try? FileManager.default.removeItem(at: server.root)
    }
    defaults.set(false, forKey: "history")
    defaults.set(true, forKey: "autoExport")
    let text = Annotation(
      tool: .text, points: [CGPoint(x: 40, y: 65)], text: "QuanPaste 8355",
      style: AnnotationStyle(rgb: 0, fontSize: 40))
    guard let white = RenderPipeline.bitmap(760, 280) else {
      throw Failure("IPC image")
    }
    white.setFillColor(CGColor.white)
    white.fill(CGRect(x: 0, y: 0, width: 760, height: 280))
    guard let base = white.makeImage(),
      let image = EditorSession(ImageDocument(source: base, annotations: [text])).rendered()
    else { throw Failure("IPC fixture") }
    let source = dataRoot.appendingPathComponent("本地 OCR.png")
    try Codec.encode(image, Export(format: "PNG")).write(to: source, options: .withoutOverwriting)
    func respond(_ name: String, cancel: Bool = false) async throws {
      try await wait("Interactive request " + name) { !app.panels.isEmpty && !app.busy }
      guard let editor = app.panels.first?.contentView as? Editor,
        app.interactive?.request.verb.rawValue == name
      else { throw Failure("Unexpected request") }
      if cancel {
        app.end()
        return
      }
      // The screenshot stays in memory. Replace it with a known blank board
      // before any command is allowed to export, sample or recognize pixels.
      editor.changeBoard(.white)
      try require(editor.board == .white, "Test board")
      editor.selection = CGRect(x: 0, y: 0, width: 520, height: 200)
      if name == "color" {
        editor.cursor = CGPoint(x: 24, y: 24)
      } else {
        var label = text
        label.style.fontSize /= editor.session.document.scale
        editor.marks = [label]
      }
      guard
        let enter = NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: editor.window?.windowNumber ?? 0,
          context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false,
          keyCode: 36)
      else { throw Failure("Interactive Return key") }
      editor.keyDown(with: enter)
    }
    @discardableResult func client(_ args: [String], code: Int32 = 0, interact: Bool = false)
      async throws -> String
    {
      let process = Process()
      process.executableURL = Bundle.main.executableURL
      process.arguments = ["--verify-command", id.uuidString] + args
      let out = Pipe()
      let err = Pipe()
      process.standardOutput = out
      process.standardError = err
      try process.run()
      defer { if process.isRunning { process.terminate() } }
      if interact { try await respond(args[0], cancel: code == CommandFailure.cancelled.rawValue) }
      try await wait("CLI " + args[0]) { !process.isRunning }
      let value = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      let diagnostic = String(
        decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      try require(
        process.terminationStatus == code,
        "CLI \(args[0]) returned \(process.terminationStatus) (expected \(code))")
      try require(
        code == 0 ? diagnostic.isEmpty : (value.isEmpty && !diagnostic.isEmpty),
        "Output streams " + args[0])
      return value.trimmingCharacters(in: .newlines)
    }
    try await client(["capture", "--bad"], code: 2)
    let ocr = ["ocr", "--file", source.path]
    let standalone = try await client(ocr)
    try require(standalone.contains("8355"), "Standalone OCR")
    try require(startChannel(server, environment: env), "Verification IPC")
    try require(try await client(ocr) == standalone, "Forwarded OCR")
    try await client(
      ["pin", "--file", dataRoot.appendingPathComponent("missing.png").path], code: 1)
    let key = try await client(["pin", "--file", source.path])
    try require(app.pinManager.items.last?.id.uuidString == key, "Pin response")
    app.busy = true
    try await client(["pin"], code: 5)
    app.busy = false
    let allowed = CGPreflightScreenCaptureAccess()
    if allowed {
      try await client(["capture", "--scroll"], code: 3, interact: true)
      let destination = dataRoot.appendingPathComponent("返回成图.png")
      let result = try await client(["capture", "--output", destination.path], interact: true)
      try require(result == destination.path, "Capture path")
      try require(try Codec.read(destination).width == 520, "Capture dimensions")
      try await client(["capture", "--output", destination.path], code: 1, interact: true)
      let color = try await client(["color", "--format", "hex"], interact: true)
      try require(color == "#FFFFFF", "Color output")
      try require(try await client(["ocr"], interact: true).contains("8355"), "Interactive OCR")
      try require(!FileManager.default.fileExists(atPath: pictures), "Duplicate auto-exports")
    } else {
      try await client(["capture"], code: 4)
    }
    try require(try await client(["history", "--search", "测试"]).isEmpty, "History response")
    try await wait("History search") {
      NSApp.windows.contains { $0.isVisible && $0.identifier?.rawValue == "QuanPaste.History" }
    }
    try await wait("History input focus") {
      (NSApp.keyWindow?.firstResponder as? NSTextView)?.string == "测试"
    }
    guard let window = NSApp.keyWindow, let field = window.firstResponder as? NSTextView else {
      throw Failure("History field")
    }
    func press(_ code: UInt16, _ letter: String) throws {
      guard
        let event = NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: .command,
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, characters: letter, charactersIgnoringModifiers: letter, isARepeat: false,
          keyCode: code)
      else { throw Failure("Key event") }
      NSApp.sendEvent(event)
    }
    try press(0, "a")
    try press(8, "c")
    try require(actionPasteboard.string(forType: .string) == "测试", "Copy query")
    actionPasteboard.clearContents()
    actionPasteboard.setString("Screenshot 8355", forType: .string)
    try press(9, "v")
    try require(field.string == "Screenshot 8355", "Paste query")
    try press(3, "f")
    try require(window.isVisible, "History focus")
    app.windowsUI.dismissHistory()
    print("PASS CLI standalone, IPC, Unicode, status codes, history; interactive", allowed)
    guard let verifyIntent else { throw Failure("Missing App Intents handlers") }
    if allowed {
      // Exercise the opposite direction from Esc. Stop the calling task
      // while it is waiting for the user, then immediately start another.
      for name in ["capture", "color", "ocr"] {
        let job = Task { @MainActor in try await performQuanAction(name, environment: env) }
        defer { job.cancel() }
        try await wait("Intent awaiting input " + name) {
          app.interactive?.request.verb.rawValue == name && !app.busy && !app.panels.isEmpty
        }
        job.cancel()
        try await wait("Intent cleanup " + name) {
          app.panels.isEmpty && app.interactive == nil && !app.busy && app.afterSelection == nil
        }
        do {
          _ = try await job.value
          throw Failure("Cancelled intent returned a value")
        } catch is CancellationError {}
      }
      print("PASS caller cancellation, cleanup and reuse for capture, color and OCR")
    }
    for name in allowed ? ["ocr", "pin", "capture", "color"] : ["ocr", "pin"] {
      let job = Task { @MainActor in try await verifyIntent(name, source) }
      if name == "color" || name == "capture" { try await respond(name) }
      try await job.value
      print("PASS App Intent handler", name)
    }
  }
}

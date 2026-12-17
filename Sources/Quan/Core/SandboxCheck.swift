#if QUAN_SANDBOX_TEST
  import AppKit
  import Darwin
  import ScreenCaptureKit

  @MainActor package func checkSandbox() async throws {
    let env = AppEnvironment.live()
    guard let id = Bundle.main.bundleIdentifier, id.hasSuffix(".sandbox"),
      env.dataRoot.path.contains("/Containers/\(id)/Data/"),
      let context = CGContext(
        data: nil, width: 640, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CocoaError(.fileWriteNoPermission) }
    guard !PrivacyPane.accessibilityTrusted else {
      throw CocoaError(.featureUnsupported)
    }
    // Validate the default sandbox socket path length, then run IPC on an isolated root.
    let sunPathLimit = MemoryLayout.size(ofValue: sockaddr_un().sun_path)
    guard LocalChannel().socketPath.utf8CString.count <= sunPathLimit else {
      throw LocalChannel.Failure.invalid
    }
    let rootURL = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent("q" + UUID().uuidString.prefix(6))
    defer { try? FileManager.default.removeItem(at: rootURL) }
    let channel = LocalChannel(root: rootURL)
    try channel.serve { data, reply in reply(data) }
    let probe = Data("sandbox".utf8)
    guard try channel.request(probe) == probe else { throw LocalChannel.Failure.invalid }
    print("Sandbox IPC passed")
    context.setFillColor(CGColor.white)
    context.fill(CGRect(x: 0, y: 0, width: 640, height: 160))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    "QuanPaste 2026".draw(
      at: CGPoint(x: 35, y: 55),
      withAttributes: [.font: NSFont.systemFont(ofSize: 42), .foregroundColor: NSColor.black])
    NSGraphicsContext.restoreGraphicsState()
    guard let image = context.makeImage() else { throw CocoaError(.fileReadCorruptFile) }
    let result = try await RecognitionService.shared.recognize(image, codes: false)
    guard result.text.contains("2026") else { throw CocoaError(.fileReadCorruptFile) }
    print("Sandbox OCR passed")
    let root = env.dataRoot.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(root)
    try await store.add(image, limit: 2)
    let ids = try await store.ids()
    guard ids.count == 1 else { throw CocoaError(.fileReadCorruptFile) }
    for format in ["PNG", "JPEG", "WEBP"] {
      let url = try Codec.save(image, Export(format: format, quality: 90, directory: root))
      let decoded = try Codec.read(url)
      guard decoded.width == image.width else { throw CocoaError(.fileReadCorruptFile) }
      print("Sandbox export:", url.lastPathComponent)
    }
    print("Sandbox history and image checks passed")
    guard CGPreflightScreenCaptureAccess() else {
      print("SKIPPED window capture: screen recording permission missing")
      return
    }
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: CGRect(x: 50, y: 50, width: 640, height: 160),
      styleMask: .borderless, backing: .buffered, defer: false)
    let view = NSImageView(frame: window.contentLayoutRect)
    view.image = NSImage(cgImage: image, size: view.bounds.size)
    window.contentView = view
    window.orderFrontRegardless()
    defer { window.orderOut(nil) }
    window.display()
    try await Task.sleep(for: .milliseconds(250))
    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    guard let screen = window.screen,
      let target = content.windows.first(where: {
        $0.windowID == CGWindowID(window.windowNumber)
          && $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
      })
    else { throw CocoaError(.fileReadUnknown) }
    let shot = try await CaptureSession.captureWindow(
      target, on: screen, scale: screen.backingScaleFactor, cursor: false)
    let recognized = try await RecognitionService.shared.recognize(shot, codes: false)
    guard recognized.text.contains("2026") else { throw CocoaError(.fileReadCorruptFile) }
    print("Sandbox test window capture and OCR passed")
  }
#endif

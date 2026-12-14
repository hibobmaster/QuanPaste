import AppKit
import XCTest

@testable import Quan

final class IntegrationTests: XCTestCase {
  @MainActor func testCompositeTransferAndExpiry() async throws {
    _ = NSApplication.shared
    let pb = NSPasteboard.withUniqueName()
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {
      pb.releaseGlobally()
      try? FileManager.default.removeItem(at: root)
    }
    let context = try XCTUnwrap(RenderPipeline.bitmap(52, 44))
    context.setFillColor(CGColor.black)
    context.fill(CGRect(x: 0, y: 0, width: 52, height: 44))
    let image = try XCTUnwrap(context.makeImage())
    try await ImageTransfer.copy(image, to: pb)
    XCTAssertNil(pb.string(forType: .fileURL))
    XCTAssertNotNil(NSImage(pasteboard: pb))
    let transfer = try ImageTransfer(image, in: root)
    try transfer.write(pb)
    XCTAssertEqual(pb.pasteboardItems?.count, 1)
    XCTAssertEqual(pb.string(forType: .fileURL), transfer.url.absoluteString)
    XCTAssertEqual(pb.data(forType: .png), try Data(contentsOf: transfer.url))
    XCTAssertEqual(NSImage(pasteboard: pb)?.size.width, 52)
    let extra = root.appendingPathComponent("keep.png")
    try Data().write(to: extra)
    let other = try ImageTransfer(image, in: root)
    XCTAssertNotEqual(other.url, transfer.url)
    ImageTransfer.purge(in: root)
    XCTAssertEqual(try Codec.read(transfer.url).width, 52)
    ImageTransfer.purge(in: root, now: Date().addingTimeInterval(86401))
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["keep.png"])
  }
  @MainActor func testSecondaryClickTrackingAndPinHints() throws {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 40, height: 30),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let view = PinDrop(frame: CGRect(x: 0, y: 0, width: 40, height: 30))
    window.contentView = view
    var buttons: [Int] = []
    view.alternateClick = { buttons.append($0.buttonNumber) }
    func event(_ type: NSEvent.EventType, x: CGFloat = 10) throws -> NSEvent {
      let e = try XCTUnwrap(
        NSEvent.mouseEvent(
          with: type, location: CGPoint(x: x, y: 12), modifierFlags: [],
          timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
          clickCount: 1, pressure: 1))
      let other = type == .otherMouseDown || type == .otherMouseUp
      let cg = try XCTUnwrap(e.cgEvent)
      cg.setIntegerValueField(.mouseEventButtonNumber, value: other ? 2 : 1)
      return try XCTUnwrap(NSEvent(cgEvent: cg))
    }
    view.rightMouseDown(with: try event(.rightMouseDown))
    view.rightMouseUp(with: try event(.rightMouseUp, x: 64))
    XCTAssertTrue(buttons.isEmpty)
    view.rightMouseDown(with: try event(.rightMouseDown))
    view.rightMouseUp(with: try event(.rightMouseUp))
    view.otherMouseDown(with: try event(.otherMouseDown))
    view.otherMouseUp(with: try event(.otherMouseUp))
    XCTAssertEqual(buttons, [1, 2])
    let binding = try XCTUnwrap(LocalBinding.all.first { $0.id == "pin.save" })
    let previous = defaults.data(forKey: binding.id)
    defer { defaults.set(previous, forKey: binding.id) }
    XCTAssertTrue(binding.set(KeyChord("F11")))
    let pin = Pin(Pin.swatch(0x441177))
    let menu = try XCTUnwrap(pin.menu(for: event(.rightMouseDown)))
    XCTAssertTrue(menu.items.contains { $0.title.hasSuffix("F11") })
    XCTAssertFalse(menu.items.contains { $0.title.hasSuffix("⌘S") })
  }
  @MainActor func testLocalFileAndBrowserDropRepresentations() throws {
    _ = NSApplication.shared
    let pb = NSPasteboard.withUniqueName()
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {
      pb.releaseGlobally()
      try? FileManager.default.removeItem(at: dir)
    }
    let context = try XCTUnwrap(RenderPipeline.bitmap(92, 56))
    context.setFillColor(CGColor.white)
    context.fill(CGRect(x: 0, y: 0, width: 92, height: 56))
    let image = try XCTUnwrap(context.makeImage())
    let file = try ImageTransfer(image, in: dir)
    XCTAssertTrue(pb.setString(file.url.absoluteString, forType: .fileURL))
    let local = try XCTUnwrap(app.pinInput(pb, allowText: false))
    XCTAssertEqual(local.base?.width, 92)
    local.closePin()
    for (type, format) in [
      (NSPasteboard.PasteboardType.png, "PNG"), (.init("public.jpeg"), "JPEG"),
      (.init("org.webmproject.webp"), "WEBP"),
    ] {
      pb.clearContents()
      let item = NSPasteboardItem()
      XCTAssertTrue(item.setString("https://example.invalid/picture", forType: .URL))
      XCTAssertTrue(item.setData(try Codec.encode(image, Export(format: format)), forType: type))
      XCTAssertTrue(pb.writeObjects([item]))
      let pin = try XCTUnwrap(app.pinInput(pb, allowText: false), format)
      XCTAssertEqual(pin.base?.height, 56)
      pin.closePin()
    }
    pb.clearContents()
    pb.setString("https://example.invalid/picture", forType: .URL)
    XCTAssertNil(app.pinInput(pb, allowText: false))
  }
  func testConfigurableMenuGesturesAndFallback() {
    let name = UUID().uuidString
    let prefs = UserDefaults(suiteName: name)!
    defer { prefs.removePersistentDomain(forName: name) }
    for (button, mod, gesture, action) in [
      (0, NSEvent.ModifierFlags(), StatusGesture.left, ShortcutAction.capture),
      (1, [], .right, .ocr), (2, [], .middle, .pin), (0, .option, .option, .scroll),
    ] {
      XCTAssertNil(StatusGesture.action(button: button, modifiers: mod, prefs: prefs))
      prefs.set(action.id, forKey: gesture.key)
      XCTAssertEqual(StatusGesture.action(button: button, modifiers: mod, prefs: prefs), action)
      XCTAssertNil(
        StatusGesture.action(button: button, modifiers: mod.union(.control), prefs: prefs))
    }
    prefs.set("unknown", forKey: StatusGesture.left.key)
    XCTAssertNil(StatusGesture.action(button: 0, modifiers: [], prefs: prefs))
  }
}

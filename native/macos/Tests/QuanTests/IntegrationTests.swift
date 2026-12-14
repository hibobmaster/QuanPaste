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

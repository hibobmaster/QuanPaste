import SwiftUI
import XCTest

@testable import Quan

final class InteractionTests: XCTestCase {
  @MainActor func testRecordingAndRollback() {
    XCTAssertEqual(Shortcut.recorded(0, .option), "A")
    XCTAssertNil(Shortcut.recorded(0, .shift))
    XCTAssertEqual(Shortcut.recorded(18, [.command, .shift]), "SHIFT+CMD+1")
    XCTAssertEqual(Shortcut.recorded(111, []), "F12")
    let manager = HotKeyManager()
    let suite = UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    manager.register = { k, _ in k != "F3" }
    var removed = [UInt32]()
    manager.unregister = { removed.append($0) }
    manager.apply(defaultKeys, prefs: prefs)
    manager.set("S", at: 0)
    XCTAssertNotNil(manager.errors[0])
    manager.apply(["F1", "F3", "H", "C", "R"], prefs: prefs)
    XCTAssertEqual(removed, [6])
    XCTAssertEqual(manager.count, 5)
    XCTAssertEqual(prefs.stringArray(forKey: "keys"), defaultKeys)
    manager.apply(["OFF", "OFF", "CTRL+1", "C", "F12"], prefs: prefs)
    XCTAssertEqual(manager.count, 3)
    XCTAssertEqual(
      validKeys(prefs.stringArray(forKey: "keys")!.joined(separator: ",")),
      Array(manager.values.prefix(5)))
    XCTAssertEqual(ActionRegistry.load(prefs), manager.values)
  }

  @MainActor func testTemporaryGallery() async throws {
    _ = NSApplication.shared
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(root)
    let image = CGContext(
      data: nil, width: 100, height: 50, bitsPerComponent: 8, bytesPerRow: 400,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      .makeImage()!
    for _ in 0..<24 { try await store.add(image, limit: 100) }
    let entries = try await store.entries()
    XCTAssertEqual(entries.count, 24)
    XCTAssertNotNil(entries.first?.day)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 680, height: 460), styleMask: [.titled, .resizable],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    for view in [
      AnyView(Gallery(store: store)),
      AnyView(ShotPreview(store: store, id: entries[0].id, action: { _ in }, move: { _ in })),
      AnyView(Form { HistorySettings(store: store) }.formStyle(.grouped)),
      AnyView(Form { ShortcutSettings() }.formStyle(.grouped)),
    ] {
      let host = NSHostingView(rootView: view)
      window.contentView = host
      window.orderBack(nil)
      for dark in [false, true] {
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setContentSize(
          dark ? NSSize(width: 960, height: 680) : NSSize(width: 680, height: 460))
        try await Task.sleep(for: .milliseconds(160))
        host.layoutSubtreeIfNeeded()
        XCTAssertFalse(host.bounds.isEmpty)
      }
      window.contentView = nil
    }
    let ids = try await store.ids()
    do {
      try await store.deleteConfirmed([ids[0]], keeping: 10)
      XCTFail()
    } catch {}
    try await store.deleteConfirmed(Array(ids.dropFirst(10)), keeping: 10)
    let kept = try await store.ids()
    XCTAssertEqual(kept, Array(ids.prefix(10)))
    try await store.deleteConfirmed(kept, keeping: nil)
    let empty = try await store.ids()
    XCTAssertTrue(empty.isEmpty)
  }
}

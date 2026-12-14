import AppKit
import XCTest

@testable import Quan

final class ActionTests: XCTestCase {
  func testGlobalMigrationAndTemporaryRelease() {
    let name = UUID().uuidString
    let prefs = UserDefaults(suiteName: name)!
    defer { prefs.removePersistentDomain(forName: name) }
    let old = ["F11", "F10", "OFF", "C", "R"]
    prefs.set(old, forKey: "keys")
    var keys = ActionRegistry.load(prefs)
    XCTAssertEqual(Array(keys.prefix(5)), old)
    XCTAssertTrue(keys.dropFirst(5).allSatisfy { $0 == "OFF" })
    keys[ShortcutAction.scroll.rawValue] = "SHIFT+CMD+4"
    let manager = HotKeyManager()
    manager.register = { _, _ in true }
    manager.apply(keys, prefs: prefs)
    XCTAssertEqual(ActionRegistry.load(prefs), keys)
    XCTAssertEqual(prefs.stringArray(forKey: "keys"), old)
    XCTAssertEqual(manager.count, 5)
    manager.excluded(true)
    XCTAssertEqual(manager.count, 0)
    manager.excluded(false)
    XCTAssertEqual(manager.count, 5)
    keys[ShortcutAction.active.rawValue] = "F11"
    XCTAssertNil(ActionRegistry.checked(keys))
    XCTAssertEqual(Set(ShortcutAction.allCases.map(\.id)).count, keys.count)
  }
  func testInAppConflicts() throws {
    let name = UUID().uuidString
    let prefs = UserDefaults(suiteName: name)!
    defer { prefs.removePersistentDomain(forName: name) }
    let binding = try XCTUnwrap(LocalBinding.all.first { $0.id == "editor.arrow" })
    XCTAssertFalse(binding.set(KeyChord("C"), prefs: prefs))
    XCTAssertFalse(binding.set(KeyChord("R"), prefs: prefs))
    XCTAssertTrue(binding.set(KeyChord("F11"), prefs: prefs))
    let save = try XCTUnwrap(LocalBinding.all.first { $0.id == "pin.save" })
    XCTAssertTrue(save.set(KeyChord("F11"), prefs: prefs))
    XCTAssertFalse(save.set(KeyChord("Space"), prefs: prefs))
  }
  func testCornerAndLens() {
    let frame = CGRect(x: -200, y: -100, width: 200, height: 100)
    XCTAssertEqual(CornerMonitor.corner(at: CGPoint(x: -199, y: -1), in: frame), 0)
    XCTAssertEqual(CornerMonitor.corner(at: CGPoint(x: -1, y: -99), in: frame), 3)
    XCTAssertNil(CornerMonitor.corner(at: frame.center, in: frame))
    let name = UUID().uuidString
    let prefs = UserDefaults(suiteName: name)!
    defer { prefs.removePersistentDomain(forName: name) }
    let sample = CGRect(x: 35, y: 10, width: 1, height: 1)
    XCTAssertEqual(LensOptions(prefs).sampleArea(sample).width, 25)
    prefs.set(15, forKey: "lensZoom")
    prefs.set(true, forKey: "lensGrid")
    let config = LensOptions(prefs)
    XCTAssertTrue(config.grid)
    XCTAssertEqual(config.sampleArea(sample).center, sample.center)
    XCTAssertEqual(config.sampleArea(sample).width, 11)
  }
  @MainActor func testPixelNudge() {
    let source = RenderPipeline.bitmap(400, 400)!.makeImage()!
    let view = Editor(source, CGRect(x: 0, y: 0, width: 200, height: 200), true)
    view.cursor = CGPoint(x: 22, y: 18)
    view.keyDown(
      with: NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
        context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
        keyCode: 124)!)
    XCTAssertEqual(view.cursor.x, 23)
    XCTAssertNil(view.selection)
  }
}

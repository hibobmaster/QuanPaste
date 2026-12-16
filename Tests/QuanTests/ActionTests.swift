import AppKit
import XCTest

@testable import Quan

final class ActionTests: XCTestCase {
  @MainActor func testGlobalMigrationAndTemporaryRelease() {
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

extension ActionTests {
  @MainActor func testExclusionsMatchOnlyTheirOwnHotkey() throws {
    let suite = UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    let target = ShortcutTarget(
      bundle: "org.test.editor", paths: ["/Applications/Example [2].app/Contents/MacOS/Editor"])
    for rule in [
      "example [2].app", "examples", "ORG.TEST", "Applications/*/MacOS/edit?r", "foo+.*",
    ] {
      XCTAssertEqual(target.matches([rule]), !["examples", "foo+.*"].contains(rule))
    }
    let manager = HotKeyManager()
    var registered = [UInt32: String]()
    manager.register = { k, t in
      registered[t] = k
      return true
    }
    manager.unregister = { t in registered[t] = nil }
    manager.load(prefs)
    manager.checkFrontmost(target)
    manager.setRules(["other", "Editor"], for: "capture")
    XCTAssertFalse(registered.values.contains(defaultKeys[0]))
    XCTAssertEqual(manager.count, 4)
    manager.set("F5", at: 0)
    XCTAssertEqual(manager.count, 4)
    manager.checkFrontmost(ShortcutTarget(bundle: "other.id", paths: []))
    XCTAssertEqual(manager.count, 4)
    manager.checkFrontmost(ShortcutTarget(bundle: "ok"))
    XCTAssertTrue(registered.values.contains("F5"))
    prefs.set(["org.test.editor"], forKey: "excludedApps")
    manager.checkFrontmost(target)
    XCTAssertEqual(manager.count, 0)
    manager.checkFrontmost(ShortcutTarget())
    XCTAssertEqual(manager.count, 5)
    manager.setRules([], for: "capture")
    XCTAssertNil(manager.rules["capture"])
  }
  @MainActor func testRecipeBindingsRollbackAndStableIDs() throws {
    let name = UUID().uuidString
    let prefs = UserDefaults(suiteName: name)!
    defer { prefs.removePersistentDomain(forName: name) }
    let manager = HotKeyManager()
    manager.register = { key, _ in key != "F4" }
    manager.load(prefs)
    manager.excluded(false)
    let a = CaptureRecipe(name: "Previous", source: .previous, command: "editor.copy")
    let b = CaptureRecipe(name: "Edit region", command: "editor.arrow")
    manager.saveRecipe(a)
    manager.saveRecipe(b)
    let i = manager.values.count
    XCTAssertEqual(manager.keys[i], "OFF")
    manager.set("F2", at: i)
    manager.set("F2", at: i + 1)
    XCTAssertNotNil(manager.errors[i + 1])
    manager.set("F2", at: 0)
    XCTAssertNotNil(manager.errors[0])
    manager.set("F4", at: i)
    XCTAssertEqual(manager.keys[i], "F2")
    manager.set("F8", at: i + 1)
    manager.setRules(["Test.*"], for: b.id.uuidString)
    manager.setRules(["Ignored"], for: a.id.uuidString)
    manager.deleteRecipe(a.id)
    XCTAssertEqual(manager.keys[i], "F8")
    XCTAssertEqual(manager.count, 6)
    manager.checkFrontmost(ShortcutTarget(bundle: "test.app"))
    XCTAssertEqual(manager.count, 5)
    let fresh = HotKeyManager()
    fresh.load(prefs)
    XCTAssertEqual(fresh.keys, manager.keys)
    XCTAssertNil(fresh.rules[a.id.uuidString])
    XCTAssertEqual(fresh.rows.last?.id, b.id.uuidString)
    XCTAssertEqual(fresh.rules[b.id.uuidString], ["Test.*"])
  }

  @MainActor func testRecipeRequiresAnExplicitSelectionAndRunsOnlyOnce() throws {
    let image = try XCTUnwrap(RenderPipeline.bitmap(160, 80)?.makeImage())
    let editor = Editor(image, image.pixelBounds, false, document: ImageDocument(source: image))
    let recipe = CaptureRecipe(name: "Mark", command: "editor.arrow")
    XCTAssertTrue(recipe.valid)
    XCTAssertFalse(CaptureRecipe(name: "Bad", command: "editor.undo").valid)
    XCTAssertFalse(CaptureRecipe(name: "Bad", source: .sized, width: 0).valid)
    XCTAssertFalse(CaptureRecipe(name: "Bad", delay: -1).valid)
    editor.recipe = recipe
    editor.selection = nil
    XCTAssertTrue(editor.performSelectionAction())
    XCTAssertEqual(editor.tool, .move)
    XCTAssertNil(editor.selection)
    editor.selection = image.pixelBounds
    XCTAssertTrue(editor.performSelectionAction())
    XCTAssertEqual(editor.tool, .arrow)
    XCTAssertNil(editor.recipe)
    XCTAssertFalse(editor.performSelectionAction())
  }
}

import AppKit
import XCTest

@testable import Quan

final class ToolbarTests: XCTestCase {
  @MainActor private func makeEditor(width: CGFloat = 1000, height: CGFloat = 600, prefs: UserDefaults) -> Editor {
    _ = NSApplication.shared
    let img = RenderPipeline.bitmap(Int(width * 2), Int(height * 2))!.makeImage()!
    let e = Editor(img, CGRect(x: 0, y: 0, width: width, height: height), false)
    e.toolbarPrefs = prefs
    e.selection = CGRect(x: 40, y: 40, width: width * 2 - 80, height: height * 2 - 80)
    return e
  }

  func testDefaultConfigAndNormalization() throws {
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    let def = ToolbarConfig.load(from: prefs)
    XCTAssertEqual(def.pinned.count, 14)
    XCTAssertEqual(def.order.count, CaptureTool.all.count)
    XCTAssertTrue(def.hasFolded)
    XCTAssertEqual(def.pinnedIndices(in: .annotate).count, 7)
    XCTAssertEqual(def.pinnedIndices(in: .capture).count, 2)
    XCTAssertEqual(def.pinnedIndices(in: .edit).count, 1)
    XCTAssertEqual(def.pinnedIndices(in: .output).count, 4)

    let malformed = ToolbarConfig(
      pinned: ["move", "bogus"],
      order: ["cancel", "copy", "move", "move", "unknown"]
    ).normalized()
    XCTAssertEqual(malformed.order.count, CaptureTool.all.count)
    XCTAssertEqual(Set(malformed.order), Set(CaptureTool.all.map(\.id)))
    XCTAssertTrue(malformed.pinned.contains("copy"))
    XCTAssertTrue(malformed.pinned.contains("cancel"))
    XCTAssertFalse(malformed.pinned.contains("bogus"))
    XCTAssertEqual(Array(malformed.orderedIDs(in: .output).suffix(2)), ["copy", "cancel"])

    malformed.save(to: prefs)
    let reloaded = ToolbarConfig.load(from: prefs)
    XCTAssertEqual(reloaded, malformed)
  }

  func testDraftToggleReorderResetAndShowAll() throws {
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    var draft = ToolbarSettingsDraft(prefs: prefs)
    XCTAssertEqual(draft.pinnedCount, 14)
    XCTAssertFalse(draft.isAllPinned)

    // Locked items cannot be unpinned or reordered.
    draft.toggle("copy")
    draft.toggle("cancel")
    XCTAssertTrue(draft.isPinned("copy"))
    XCTAssertTrue(draft.isPinned("cancel"))
    XCTAssertFalse(draft.config.canMove("copy", in: .output, by: -1))
    XCTAssertFalse(draft.config.canMove("cancel", in: .output, by: 1))

    // Toggle folded tool onto main bar and back.
    XCTAssertFalse(draft.isPinned("ellipse"))
    draft.toggle("ellipse")
    XCTAssertTrue(draft.isPinned("ellipse"))
    XCTAssertEqual(draft.pinnedCount, 15)
    draft.toggle("ellipse")
    XCTAssertFalse(draft.isPinned("ellipse"))

    // Within-group reorder via moveDown / moveUp / drag-drop move(_:before:in:).
    let beforeAnnotate = draft.config.orderedIDs(in: .annotate)
    draft.moveDown(beforeAnnotate[0], in: .annotate)
    let afterDown = draft.config.orderedIDs(in: .annotate)
    XCTAssertEqual(afterDown[0], beforeAnnotate[1])
    XCTAssertEqual(afterDown[1], beforeAnnotate[0])

    draft.move(beforeAnnotate[2], before: afterDown[0], in: .annotate)
    XCTAssertEqual(draft.config.orderedIDs(in: .annotate)[0], beforeAnnotate[2])

    // Cross-group move is ignored.
    let beforeEdit = draft.config.orderedIDs(in: .edit)
    draft.move(beforeAnnotate[2], before: beforeEdit[0], in: .edit)
    XCTAssertEqual(draft.config.orderedIDs(in: .edit), beforeEdit)

    // Show all & commit posts notification.
    let notified = expectation(forNotification: .captureToolbarDidChange, object: nil)
    draft.showAll()
    XCTAssertTrue(draft.isAllPinned)
    XCTAssertEqual(draft.pinnedCount, CaptureTool.all.count)
    draft.commit(to: prefs)
    wait(for: [notified], timeout: 1)
    XCTAssertEqual(ToolbarConfig.load(from: prefs).pinned.count, CaptureTool.all.count)

    draft.resetToDefaults()
    XCTAssertEqual(draft.config, .default)
  }

  @MainActor func testLayoutDividersOverflowAndActiveFoldedIndicator() throws {
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    let e = makeEditor(width: 900, height: 600, prefs: prefs)
    // Default layout has 5 non-empty sections: annotate, capture, edit, more, output -> 4 dividers.
    let defaultLayout = e.toolbarLayout
    XCTAssertEqual(defaultLayout.dividerXs.count, 4)
    XCTAssertTrue(defaultLayout.indices.contains(-1))
    XCTAssertNil(e.activeFoldedTool)

    // Activating a folded tool exposes activeFoldedTool while keeping toolbar layout fixed.
    e.tool = .ellipse
    XCTAssertEqual(e.activeFoldedTool?.tool, .ellipse)
    XCTAssertEqual(e.toolbarLayout, defaultLayout)

    // Render toolbar with folded active tool to verify drawing path has no issues.
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 600, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    let gfx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = gfx
    e.drawToolbar()
    e.tool = .rectangle
    XCTAssertNil(e.activeFoldedTool)
    e.drawToolbar()
    NSGraphicsContext.restoreGraphicsState()

    // Emptying middle groups omits extra dividers cleanly.
    var sparse = ToolbarConfig.default
    sparse.pinned = ["move", "copy", "cancel"]
    e.toolbarConfig = sparse.normalized()
    // Sections: annotate (1), more (-1), output (2) -> 2 dividers.
    XCTAssertEqual(e.toolbarLayout.dividerXs.count, 2)

    // All pinned on wide frame hides ••• and has 3 dividers across 4 groups.
    e.setFrameSize(NSSize(width: 1280, height: 600))
    e.toolbarConfig = .allPinned
    XCTAssertFalse(e.toolbarIndices.contains(-1))
    XCTAssertEqual(e.toolbarLayout.dividerXs.count, 3)

    // Live reload via notification when window-attached.
    let win = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 900, height: 600), styleMask: .borderless,
      backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    defer { win.close() }
    win.contentView = e
    ToolbarConfig.default.save(to: prefs)
    XCTAssertEqual(e.toolbarConfig, .default)
  }

  @MainActor func testMoreMenuGroupingAndContextMenu() throws {
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    let e = makeEditor(width: 900, height: 600, prefs: prefs)
    e.tool = .redact
    let menu = e.moreMenu()
    let headers = menu.items.filter { $0.isSectionHeader }
    XCTAssertEqual(headers.count, 4)
    let redactItem = menu.items.first { $0.title.contains(CaptureTool.all.first { $0.tool == .redact }!.title) }
    XCTAssertEqual(redactItem?.state, .on)
    XCTAssertEqual(menu.items.last?.title, tr("自定义工具栏…", "自訂工具列…", "Customize Toolbar…"))

    let ctx = e.toolbarContextMenu()
    XCTAssertEqual(ctx.items.count, 2)
    XCTAssertEqual(ctx.items[0].title, tr("自定义工具栏…", "自訂工具列…", "Customize Toolbar…"))
    XCTAssertEqual(ctx.items[1].title, tr("恢复默认工具栏", "恢復預設工具列", "Reset Toolbar to Defaults"))
  }
}

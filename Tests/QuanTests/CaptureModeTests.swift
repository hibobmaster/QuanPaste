import AppKit
import XCTest

@testable import Quan

final class CaptureModeTests: XCTestCase {
  func testRegionScalingAndRestoration() {
    let bounds = CGRect(x: 0, y: 0, width: 600, height: 400)
    let r = CGRect(x: 20, y: 30, width: 400, height: 250)
    let name = UUID().uuidString
    let prefs = UserDefaults(suiteName: name)!
    defer { prefs.removePersistentDomain(forName: name) }
    CaptureRegion(display: 2, rect: r, scale: 2).save(prefs)
    let last = CaptureRegion.load(prefs)
    XCTAssertNil(last?.restored(on: 1, scale: 1, in: bounds))
    XCTAssertEqual(
      last?.restored(on: 2, scale: 1, in: bounds), CGRect(x: 10, y: 15, width: 200, height: 125))
    XCTAssertEqual(CaptureRegion.size("100 × 50", scale: 2), CGSize(width: 200, height: 100))
    XCTAssertNil(CaptureRegion.size("0 x 512"))
    XCTAssertNil(CaptureRegion.size("inf x 40"))
    let constrained = CaptureRegion.constrained(r, aspect: 1, in: bounds)
    XCTAssertEqual(constrained.size, CGSize(width: 400, height: 400))
    XCTAssertTrue(bounds.contains(constrained))
    let wide = CaptureRegion.constrained(
      r, aspect: 2, in: bounds, anchor: CGPoint(x: r.maxX, y: r.minY))
    XCTAssertEqual(wide.width, 500)
    XCTAssertTrue(bounds.contains(wide))
  }
  @MainActor func testCancelDelay() async {
    let session = CaptureSession()
    var triggered = false
    session.schedule(1, status: nil) { triggered = true }
    let task = session.countdown
    session.cancel(nil)
    await task?.value
    XCTAssertFalse(triggered)
    XCTAssertNil(session.countdown)
  }
}

extension CaptureModeTests {
  @MainActor func testOddDimensionsAndLogicalPointsSurviveCanvasZoom() throws {
    let bounds = CGRect(x: 0, y: 0, width: 800, height: 640)
    let size = CGSize(width: 401, height: 155)
    let r = CaptureRegion.centered(size, in: bounds)
    XCTAssertEqual(r.origin, CGPoint(x: 199, y: 242))
    XCTAssertEqual(r.integral.size, size)
    let source = try XCTUnwrap(RenderPipeline.bitmap(800, 640)?.makeImage())
    let doc = ImageDocument(source: source, scale: 2)
    let e = Editor(source, bounds, false, document: doc)
    e.logicalUnits = true
    XCTAssertEqual(e.dimensions(r), "200.5 × 77.5 pt")
    e.canvas?.zoom(by: 3, at: bounds.center)
    XCTAssertEqual(e.dimensions(r), "200.5 × 77.5 pt")
    XCTAssertEqual(CaptureRegion.size("200.5 × 77.5", scale: 2), size)
    XCTAssertEqual(CaptureRegion.centered(CGSize(width: 900, height: 1200), in: bounds), bounds)
  }
  func testFocusGuardRejectsWindowSwitchesAndOcclusion() {
    let point = CGPoint(x: 50, y: 50)
    let rect = CGRect(x: 0, y: 0, width: 200, height: 200)
    let target = ScrollTarget(pid: 11, window: 4, bounds: rect)
    let covering = ScrollTarget(pid: 12, window: 5, bounds: rect)
    let moved = ScrollTarget(pid: 11, window: 4, bounds: rect.offsetBy(dx: 5, dy: 0))
    let dialog = ScrollTarget(pid: 11, window: 6, bounds: rect.offsetBy(dx: 480, dy: 0))
    XCTAssertTrue(target.isFocused(point, front: 11, windows: [target, covering]))
    XCTAssertFalse(target.isFocused(point, front: 12, windows: [target]))
    XCTAssertFalse(target.isFocused(point, front: 11, windows: [covering, target]))
    XCTAssertFalse(target.isFocused(point, front: 11, windows: [dialog, target]))
    XCTAssertFalse(target.isFocused(point, front: 11, windows: [moved]))
  }

  func testFullScreenToolbarNeedsIndependentDocumentFocus() {
    let rect = CGRect(x: 0, y: 33, width: 1470, height: 923)
    let doc = ScrollTarget(pid: 11, window: 3, bounds: rect)
    let toolbar = ScrollTarget(
      pid: 11, window: 4, bounds: CGRect(x: 0, y: 33, width: 1470, height: 68))
    let windows = [toolbar, doc]
    let p = rect.center
    XCTAssertEqual(ScrollTarget.activeWindow(for: 11, windows: windows) { rect }, doc)
    XCTAssertTrue(doc.isFocused(p, front: 11, windows: windows) { rect })
    XCTAssertFalse(doc.isFocused(p, front: 11, windows: windows))
    XCTAssertFalse(doc.isFocused(p, front: 11, windows: windows) { toolbar.bounds })
    XCTAssertFalse(doc.isFocused(p, front: 12, windows: windows) { rect })
    XCTAssertFalse(doc.isFocused(toolbar.bounds.center, front: 11, windows: windows) { rect })
    XCTAssertFalse(toolbar.isFocused(toolbar.bounds.center, front: 11, windows: windows) { rect })
    let dialog = ScrollTarget(pid: 11, window: 5, bounds: toolbar.bounds.offsetBy(dx: 0, dy: 10))
    XCTAssertFalse(doc.isFocused(p, front: 11, windows: [dialog, doc]) { rect })
    XCTAssertFalse(doc.isFocused(p, front: 11, windows: [toolbar, dialog, doc]) { rect })
    XCTAssertTrue(
      doc.isFocused(p, front: 11, windows: [doc]) {
        XCTFail("Ordinary windows do not need an AX round trip")
        return nil
      })
  }

  func testBrowserWithSeparateTabsToolbarAndContent() {
    func target(_ id: UInt32, _ y: CGFloat, _ height: CGFloat, width: CGFloat = 1470)
      -> ScrollTarget
    {
      ScrollTarget(pid: 12, window: id, bounds: CGRect(x: 0, y: y, width: width, height: height))
    }
    let tabs = target(1, 33, 41)
    let toolbar = target(2, 74, 47)
    let overlay = target(3, 33, 124)
    let page = target(4, 121, 835)
    let point = page.bounds.center
    let stack = [tabs, toolbar, overlay, page]
    XCTAssertEqual(ScrollTarget.activeWindow(for: 12, windows: stack) { page.bounds }, page)
    XCTAssertTrue(page.isFocused(point, front: 12, windows: stack) { page.bounds })
    XCTAssertTrue(page.isFocused(point, front: 12, windows: [toolbar, tabs, page]) { page.bounds })
    XCTAssertFalse(page.isFocused(point, front: 12, windows: stack))
    XCTAssertFalse(page.isFocused(point, front: 12, windows: stack) { tabs.bounds })
    XCTAssertFalse(
      page.isFocused(CGPoint(x: 45, y: 136), front: 12, windows: stack) { page.bounds })
    for other in [target(5, 33, 20), target(6, 33, 100, width: 800), target(7, 33, 520)] {
      XCTAssertFalse(
        page.isFocused(point, front: 12, windows: [other, toolbar, page]) { page.bounds })
    }
    // Chromium bottom-left link-preview status bubble and 1pt Retina AX frame rounding
    // should not falsely trigger "Target lost focus" while the page remains focused.
    let statusBubble = ScrollTarget(
      pid: 12, window: 8, bounds: CGRect(x: 0, y: 932, width: 320, height: 24))
    XCTAssertEqual(
      ScrollTarget.activeWindow(for: 12, windows: [statusBubble, page]) { page.bounds }, page)
    XCTAssertTrue(
      page.isFocused(point, front: 12, windows: [statusBubble, page]) { page.bounds })
    XCTAssertTrue(
      page.isFocused(point, front: 12, windows: [statusBubble, tabs, toolbar, page]) {
        CGRect(x: 0, y: 122, width: 1470, height: 834)
      })
  }
}

extension CaptureModeTests {
  @MainActor func testHeldRefreshIsSerialAndPreservesEdits() async throws {
    let image = try XCTUnwrap(RenderPipeline.bitmap(60, 60)?.makeImage())
    let editor = Editor(
      image, image.pixelBounds, false, document: ImageDocument(source: image, scale: 1))
    let mark = Annotation(tool: .line, points: [.zero, CGPoint(x: 10, y: 10)])
    editor.marks = [mark]
    var count = 0
    editor.beginRefresh(held: true) {
      count += 1
      if count >= 2 { editor.releaseRefresh() }
      return image
    }
    editor.beginRefresh(held: true) {
      XCTFail("overlap")
      return image
    }
    let app = AppEnvironment.current.agent
    await editor.refreshTask?.value
    XCTAssertEqual(count, 2)
    XCTAssertEqual(editor.selection, image.pixelBounds)
    XCTAssertEqual(editor.marks, [mark])
    XCTAssertFalse(app.busy)
    editor.beginRefresh(held: true) {
      count += 1
      return image
    }
    editor.releaseRefresh()
    await editor.refreshTask?.value
    XCTAssertEqual(count, 3)
    editor.beginRefresh(held: true) {
      XCTFail("cancelled")
      return image
    }
    let task = editor.refreshTask
    editor.stopRefresh()
    await task?.value
    XCTAssertNil(editor.refreshTask)
    XCTAssertFalse(app.busy)
  }
}

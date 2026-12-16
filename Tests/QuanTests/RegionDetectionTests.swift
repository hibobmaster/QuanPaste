import AppKit
import XCTest

@testable import Quan

final class RegionDetectionTests: XCTestCase {
  func testWindowFilteringDropsInvisibleDockBackdropAndKeepsRealSurfaces() {
    let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
    let raw: [DetectedWindow.RawInfo] = [
      // Cursor shield at huge layer -> drop
      .init(
        pid: 1, windowID: 1, layer: 2_147_483_630, alpha: 1, owner: "Window Server", name: "",
        bounds: CGRect(x: 200, y: 100, width: 28, height: 40)),
      // Real Menu Bar -> keep as .menuBar
      .init(
        pid: 1, windowID: 2, layer: 24, alpha: 1, owner: "Window Server", name: "Menubar",
        bounds: CGRect(x: 0, y: 0, width: 1470, height: 33)),
      // Full-screen transparent Dock backdrop -> drop!
      .init(
        pid: 2, windowID: 3, layer: 20, alpha: 1, owner: "Dock", name: "",
        bounds: CGRect(x: 0, y: 0, width: 1470, height: 956)),
      // Spotlight / Popover panel -> keep as .floating
      .init(
        pid: 3, windowID: 4, layer: 23, alpha: 1, owner: "Spotlight", name: "",
        bounds: CGRect(x: 380, y: 200, width: 680, height: 420)),
      // Context menu -> keep as .floating
      .init(
        pid: 4, windowID: 5, layer: 101, alpha: 1, owner: "Finder", name: "",
        bounds: CGRect(x: 500, y: 300, width: 220, height: 280)),
      // Tiny 12x12 helper proxy -> drop
      .init(
        pid: 5, windowID: 6, layer: 0, alpha: 1, owner: "Chrome", name: "",
        bounds: CGRect(x: 10, y: 10, width: 12, height: 12)),
      // Own app window -> drop
      .init(
        pid: 999, windowID: 7, layer: 0, alpha: 1, owner: "QuanPaste", name: "",
        bounds: CGRect(x: 100, y: 100, width: 400, height: 300)),
      // Normal app window -> keep as .window
      .init(
        pid: 6, windowID: 8, layer: 0, alpha: 1, owner: "Antigravity", name: "",
        bounds: CGRect(x: 20, y: 33, width: 1400, height: 833)),
      // Desktop widget below layer 0 -> keep as .widget
      .init(
        pid: 7, windowID: 9, layer: -2_147_483_601, alpha: 1, owner: "Notification Center",
        name: "", bounds: CGRect(x: 8, y: 41, width: 180, height: 180)),
    ]

    let filtered = DetectedWindow.filter(raw, excludingPID: 999, screens: [screen])
    XCTAssertEqual(filtered.map(\.windowID), [2, 4, 5, 8, 9])
    XCTAssertEqual(filtered.map(\.kind), [.menuBar, .floating, .floating, .window, .widget])
  }

  func testCompositeBrowserChromePromotesWholeWindowAndKeepsBehindWindows() {
    let tabs = DetectedWindow(
      pid: 12, windowID: 1, layer: 0, bounds: CGRect(x: 0, y: 33, width: 1470, height: 41),
      kind: .window)
    let toolbar = DetectedWindow(
      pid: 12, windowID: 2, layer: 0, bounds: CGRect(x: 0, y: 74, width: 1470, height: 47),
      kind: .window)
    let page = DetectedWindow(
      pid: 12, windowID: 3, layer: 0, bounds: CGRect(x: 0, y: 121, width: 1470, height: 800),
      kind: .window)
    let statusBubble = DetectedWindow(
      pid: 12, windowID: 4, layer: 0, bounds: CGRect(x: 0, y: 897, width: 300, height: 24),
      kind: .window)
    let behindFinder = DetectedWindow(
      pid: 20, windowID: 5, layer: 0, bounds: CGRect(x: 100, y: 50, width: 900, height: 600),
      kind: .window)

    // Hovering over the Chrome tab bar should select the full composite Chrome window (y: 33..921).
    let overTabs = RegionDetector.windows(
      at: CGPoint(x: 200, y: 55), in: [tabs, toolbar, page, behindFinder])
    XCTAssertEqual(overTabs.primary?.windowID, 3)
    XCTAssertEqual(overTabs.primaryBounds, CGRect(x: 0, y: 33, width: 1470, height: 888))
    XCTAssertEqual(overTabs.auxSubRect, tabs.bounds)
    XCTAssertEqual(overTabs.behind.map(\.windowID), [5])

    // Hovering over the page body below split Chrome tabs + toolbar should also include
    // the full composite browser window, with the page body available as a sub-region.
    let overPage = RegionDetector.windows(
      at: CGPoint(x: 400, y: 400), in: [tabs, toolbar, page, behindFinder])
    XCTAssertEqual(overPage.primary?.windowID, 3)
    XCTAssertEqual(overPage.primaryBounds, CGRect(x: 0, y: 33, width: 1470, height: 888))
    XCTAssertEqual(overPage.auxSubRect, page.bounds)

    // Hovering over the bottom-left link preview bubble should still promote the page window.
    let overBubble = RegionDetector.windows(
      at: CGPoint(x: 100, y: 905), in: [statusBubble, page])
    XCTAssertEqual(overBubble.primary?.windowID, 3)
    XCTAssertEqual(overBubble.primaryBounds, page.bounds)
    XCTAssertEqual(overBubble.auxSubRect, statusBubble.bounds)
  }

  func testWindowFirstOrderClipsOverflowDeduplicatesWrappersAndPutsScreenLast() {
    let full = CGRect(x: 0, y: 0, width: 2880, height: 1800)
    let windowRect = CGRect(x: 200, y: 200, width: 1600, height: 1200)
    let behindRect = CGRect(x: 100, y: 100, width: 2000, height: 1400)
    let cursor = CGPoint(x: 600, y: 600)

    let axSamples: [AXRegionSample] = [
      // Tiny noise button (10x10pt = 20x20px) -> filtered out (< 18pt = 36px)
      .init(rect: CGRect(x: 590, y: 590, width: 20, height: 20), role: kAXButtonRole),
      // Real button (80x36pt = 160x72px) -> kept
      .init(rect: CGRect(x: 520, y: 570, width: 160, height: 72), role: kAXButtonRole),
      // Card container
      .init(rect: CGRect(x: 400, y: 400, width: 600, height: 400), role: kAXGroupRole),
      // Near-duplicate wrapper differing by 2px on each side -> deduplicated
      .init(rect: CGRect(x: 398, y: 398, width: 604, height: 404), role: kAXGroupRole),
      // Overflowing scrolled container extending far outside window -> clipped to windowRect,
      // which matches windowRect and gets deduplicated instead of spilling outside!
      .init(rect: CGRect(x: 180, y: -500, width: 1640, height: 4000), role: kAXScrollAreaRole),
      // Main content pane inside window
      .init(rect: CGRect(x: 350, y: 200, width: 1450, height: 1120), role: kAXScrollAreaRole),
    ]
    let edgeBox = CGRect(x: 480, y: 500, width: 240, height: 200)

    let choices = RegionDetector.buildChoices(
      cursor: cursor, full: full, scale: 2, preferScroll: false,
      primaryKind: .window, primaryRect: windowRect, auxSubRect: nil,
      behindRects: [behindRect], axSamples: axSamples, edgeBox: edgeBox)

    // 0: Window (default — never hijacked by edgeBox or tiny leaf!)
    XCTAssertEqual(choices.first?.rect, windowRect)
    XCTAssertEqual(choices.first?.kind, .window)
    // Last: Full screen (1 step backward via Shift+Tab / Scroll Up!)
    XCTAssertEqual(choices.last?.rect, full)
    XCTAssertEqual(choices.last?.kind, .screen)
    // Underlying window appears before full screen
    XCTAssertEqual(choices[choices.count - 2].rect, behindRect)
    XCTAssertEqual(choices[choices.count - 2].kind, .behindWindow)
    // Sub-regions strictly inside windowRect, ordered largest -> smallest, deduplicated
    let subs = choices.dropFirst().dropLast(2)
    XCTAssertEqual(
      subs.map(\.rect),
      [
        CGRect(x: 350, y: 200, width: 1450, height: 1120),
        CGRect(x: 400, y: 400, width: 600, height: 400),
        edgeBox,
        CGRect(x: 520, y: 570, width: 160, height: 72),
      ])
    for sub in subs {
      XCTAssertTrue(windowRect.contains(sub.rect))
    }
  }

  func testScrollModePromotesScrollAreaOverWindow() {
    let full = CGRect(x: 0, y: 0, width: 2880, height: 1800)
    let windowRect = CGRect(x: 200, y: 200, width: 1600, height: 1200)
    let scrollPane = CGRect(x: 420, y: 200, width: 1380, height: 1100)
    let cursor = CGPoint(x: 800, y: 600)

    let choices = RegionDetector.buildChoices(
      cursor: cursor, full: full, scale: 2, preferScroll: true,
      primaryKind: .window, primaryRect: windowRect, auxSubRect: nil,
      behindRects: [],
      axSamples: [
        .init(rect: scrollPane, role: "AXWebArea")
      ], edgeBox: CGRect(x: 700, y: 500, width: 200, height: 200))

    XCTAssertEqual(choices[0], DetectedChoice(rect: scrollPane, kind: .scrollArea))
    XCTAssertEqual(choices[1], DetectedChoice(rect: windowRect, kind: .window))
    XCTAssertEqual(choices.last, DetectedChoice(rect: full, kind: .screen))
  }

  @MainActor func testTabSelectionSurvivesHandJitterAndClickThreshold() throws {
    _ = NSApplication.shared
    let image = try XCTUnwrap(RenderPipeline.bitmap(1400, 800)?.makeImage())
    let screenFrame = CGRect(x: 0, y: 0, width: 700, height: 400)
    let editor = Editor(image, screenFrame, false)
    let winRect = CGRect(x: 100, y: 100, width: 1000, height: 600)
    let subRect = CGRect(x: 200, y: 200, width: 400, height: 300)
    editor.selection = nil
    editor.cursor = CGPoint(x: 350, y: 350)
    editor.detectedChoices = [
      DetectedChoice(rect: winRect, kind: .window),
      DetectedChoice(rect: subRect, kind: .region),
      DetectedChoice(rect: editor.full, kind: .screen),
    ]
    editor.candidate = 0

    // Press Tab to pick subRect.
    editor.cycleCandidate(step: 1)
    XCTAssertEqual(editor.hover, subRect)

    // Small 4pt mouse twitch (8px at 2x) must NOT reset candidate back to 0!
    let jitterEvent = try XCTUnwrap(
      NSEvent.mouseEvent(
        with: .mouseMoved, location: CGPoint(x: 179, y: 177), modifierFlags: [],
        timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
    editor.mouseMoved(with: jitterEvent)
    XCTAssertEqual(editor.hover, subRect)

    // Clicking with a 2pt hand slip during press-release must select `subRect`, NOT a 2x2 drag box.
    let down = try XCTUnwrap(
      NSEvent.mouseEvent(
        with: .leftMouseDown, location: CGPoint(x: 179, y: 177), modifierFlags: [],
        timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    let slightDrag = try XCTUnwrap(
      NSEvent.mouseEvent(
        with: .leftMouseDragged, location: CGPoint(x: 181, y: 178), modifierFlags: [],
        timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    let up = try XCTUnwrap(
      NSEvent.mouseEvent(
        with: .leftMouseUp, location: CGPoint(x: 181, y: 178), modifierFlags: [],
        timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
    editor.mouseDown(with: down)
    editor.mouseDragged(with: slightDrag)
    XCTAssertNil(editor.selection)
    editor.mouseUp(with: up)
    XCTAssertEqual(editor.selection, subRect)
  }
}

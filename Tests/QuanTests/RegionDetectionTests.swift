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

  func testSamePIDModalWindowIsNotSwallowedWhileChromeStillPromotes() {
    let main = DetectedWindow(
      pid: 10, windowID: 1, layer: 0, bounds: CGRect(x: 100, y: 100, width: 1100, height: 700),
      kind: .window)
    let modal = DetectedWindow(
      pid: 10, windowID: 2, layer: 0, bounds: CGRect(x: 350, y: 220, width: 480, height: 320),
      kind: .window)
    let bubble = DetectedWindow(
      pid: 10, windowID: 3, layer: 0, bounds: CGRect(x: 100, y: 770, width: 320, height: 26),
      kind: .window)

    let overModal = RegionDetector.windows(at: CGPoint(x: 500, y: 360), in: [modal, main])
    XCTAssertEqual(overModal.primary?.windowID, 2)
    XCTAssertEqual(overModal.primaryBounds, modal.bounds)
    XCTAssertEqual(overModal.behind.map(\.windowID), [1])

    let overBubble = RegionDetector.windows(at: CGPoint(x: 180, y: 780), in: [bubble, main])
    XCTAssertEqual(overBubble.primary?.windowID, 1)
    XCTAssertEqual(overBubble.primaryBounds, main.bounds)
    XCTAssertEqual(overBubble.auxSubRect, bubble.bounds)
  }

  func testNaturalAutoTargetSelectionFollowsUserHabits() {
    let full = CGRect(x: 0, y: 0, width: 2880, height: 1800)
    let windowRect = CGRect(x: 200, y: 200, width: 1800, height: 1200)  // 900x600 pt
    let paneRect = CGRect(x: 260, y: 240, width: 1100, height: 1040)
    let mediaRect = CGRect(x: 400, y: 400, width: 500, height: 360)
    let cardRect = CGRect(x: 420, y: 420, width: 460, height: 320)
    let buttonRect = CGRect(x: 520, y: 520, width: 140, height: 64)

    // 1. Top chrome (within 46pt of window maxY) -> defaults to window.
    let chromeCursor = CGPoint(x: 600, y: windowRect.maxY - 30 * 2)
    let chromePlan = RegionDetector.plan(
      cursor: chromeCursor, full: full, scale: 2, preferScroll: false,
      primaryKind: .window, primaryRect: windowRect, auxSubRect: nil, behindRects: [],
      axSamples: [
        .init(rect: CGRect(x: 400, y: 1280, width: 400, height: 100), role: kAXToolbarRole)
      ], edgeBoxes: [])
    XCTAssertEqual(chromePlan.choices[chromePlan.defaultIndex].kind, .window)

    // 2. Outer border (within 16pt of left edge) -> defaults to window.
    let borderCursor = CGPoint(x: windowRect.minX + 10 * 2, y: 700)
    let borderPlan = RegionDetector.plan(
      cursor: borderCursor, full: full, scale: 2, preferScroll: false,
      primaryKind: .window, primaryRect: windowRect, auxSubRect: nil, behindRects: [],
      axSamples: [
        .init(rect: CGRect(x: 204, y: 240, width: 400, height: 1000), role: kAXScrollAreaRole)
      ], edgeBoxes: [])
    XCTAssertEqual(borderPlan.choices[borderPlan.defaultIndex].kind, .window)

    // 3. Compact window (< 480x360 pt) -> defaults to window.
    let smallWindow = CGRect(x: 200, y: 200, width: 700, height: 500)
    let smallPlan = RegionDetector.plan(
      cursor: CGPoint(x: 500, y: 450), full: full, scale: 2, preferScroll: false,
      primaryKind: .window, primaryRect: smallWindow, auxSubRect: nil, behindRects: [],
      axSamples: [
        .init(rect: CGRect(x: 300, y: 300, width: 400, height: 300), role: kAXImageRole)
      ], edgeBoxes: [])
    XCTAssertEqual(smallPlan.choices[smallPlan.defaultIndex].kind, .window)

    // 4. Multi-pane window with media + structural pane + button -> picks media over pane/button.
    let mediaPlan = RegionDetector.plan(
      cursor: CGPoint(x: 580, y: 550), full: full, scale: 2, preferScroll: false,
      primaryKind: .window, primaryRect: windowRect, auxSubRect: nil, behindRects: [],
      axSamples: [
        .init(rect: buttonRect, role: kAXButtonRole),
        .init(rect: mediaRect, role: kAXImageRole),
        .init(rect: paneRect, role: kAXScrollAreaRole),
      ], edgeBoxes: [])
    XCTAssertEqual(mediaPlan.choices[mediaPlan.defaultIndex].rect, mediaRect)

    // 5. Edge-confirmed card (AXGroup + edgeConfirmed) beats unconfirmed container & window.
    let cardPlan = RegionDetector.plan(
      cursor: CGPoint(x: 580, y: 550), full: full, scale: 2, preferScroll: false,
      primaryKind: .window, primaryRect: windowRect, auxSubRect: nil, behindRects: [],
      axSamples: [
        .init(rect: buttonRect, role: kAXButtonRole),
        .init(rect: cardRect, role: kAXGroupRole, edgeConfirmed: true),
      ], edgeBoxes: [])
    XCTAssertEqual(cardPlan.choices[cardPlan.defaultIndex].rect, cardRect)

    // 6. Enclosing modal sheet wins over underlying media/pane.
    let modalRect = CGRect(x: 360, y: 320, width: 680, height: 480)
    let modalPlan = RegionDetector.plan(
      cursor: CGPoint(x: 580, y: 550), full: full, scale: 2, preferScroll: false,
      primaryKind: .window, primaryRect: windowRect, auxSubRect: nil, behindRects: [],
      axSamples: [
        .init(rect: mediaRect, role: kAXImageRole),
        .init(rect: modalRect, role: kAXSheetRole),
      ], edgeBoxes: [])
    XCTAssertEqual(modalPlan.choices[modalPlan.defaultIndex].rect, modalRect)

    // 7. Unconfirmed generic AXGroup alone inside a window -> defaults safely to window.
    let plainPlan = RegionDetector.plan(
      cursor: CGPoint(x: 580, y: 550), full: full, scale: 2, preferScroll: false,
      primaryKind: .window, primaryRect: windowRect, auxSubRect: nil, behindRects: [],
      axSamples: [
        .init(rect: cardRect, role: kAXGroupRole, edgeConfirmed: false)
      ], edgeBoxes: [])
    XCTAssertEqual(plainPlan.choices[plainPlan.defaultIndex].kind, .window)
  }

  func testScrolledViewportClippingWrapperDedupAndScaleBalancedPruning() {
    let full = CGRect(x: 0, y: 0, width: 2880, height: 1800)
    let windowRect = CGRect(x: 100, y: 100, width: 2000, height: 1400)
    let scrollArea = CGRect(x: 300, y: 300, width: 1000, height: 800)
    let overflowingChild = CGRect(x: 320, y: 150, width: 920, height: 1150)  // spills above & below
    let wrapperNearScroll = CGRect(x: 308, y: 292, width: 984, height: 816)  // >90% within 8px
    let cursor = CGPoint(x: 600, y: 600)

    let clippedPlan = RegionDetector.plan(
      cursor: cursor, full: full, scale: 2, preferScroll: false,
      primaryKind: .window, primaryRect: windowRect, auxSubRect: nil, behindRects: [],
      axSamples: [
        .init(rect: overflowingChild, role: "AXArticle"),
        .init(rect: wrapperNearScroll, role: kAXGroupRole),
        .init(rect: scrollArea, role: kAXScrollAreaRole),
      ], edgeBoxes: [])

    let subs = clippedPlan.choices.filter { $0.kind == .scrollArea || $0.kind == .region }
    XCTAssertEqual(subs.first?.kind, .scrollArea)
    XCTAssertEqual(subs.first?.rect, scrollArea)
    for sub in subs {
      XCTAssertTrue(scrollArea.contains(sub.rect))
    }

    // 9 nested levels -> scale-balanced pruning retains max 6 sub-regions including middle & innermost.
    let nested: [AXRegionSample] = [
      .init(rect: CGRect(x: 560, y: 575, width: 100, height: 50), role: kAXButtonRole),
      .init(rect: CGRect(x: 520, y: 550, width: 180, height: 100), role: kAXGroupRole),
      .init(rect: CGRect(x: 490, y: 530, width: 240, height: 140), role: kAXGroupRole),
      .init(rect: CGRect(x: 460, y: 500, width: 300, height: 200), role: "AXArticle", edgeConfirmed: true),
      .init(rect: CGRect(x: 420, y: 460, width: 420, height: 280), role: kAXGroupRole),
      .init(rect: CGRect(x: 380, y: 420, width: 520, height: 360), role: kAXGroupRole),
      .init(rect: CGRect(x: 340, y: 380, width: 640, height: 480), role: kAXGroupRole),
      .init(rect: CGRect(x: 300, y: 340, width: 780, height: 600), role: kAXGroupRole),
      .init(rect: CGRect(x: 260, y: 300, width: 920, height: 740), role: kAXScrollAreaRole),
    ]
    let prunedPlan = RegionDetector.plan(
      cursor: cursor, full: full, scale: 2, preferScroll: false,
      primaryKind: .window, primaryRect: windowRect, auxSubRect: nil, behindRects: [],
      axSamples: nested, edgeBoxes: [])
    let prunedSubs = prunedPlan.choices.dropFirst().dropLast()
    XCTAssertEqual(prunedSubs.count, 6)
    XCTAssertEqual(prunedSubs.first?.rect, CGRect(x: 260, y: 300, width: 920, height: 740))
    XCTAssertEqual(prunedSubs.last?.rect, CGRect(x: 560, y: 575, width: 100, height: 50))
    XCTAssertTrue(prunedSubs.contains { $0.rect == CGRect(x: 460, y: 500, width: 300, height: 200) })
  }

  @MainActor func testMultiDisplayDetectionIgnoresRemoteCursorAndResumesOnEntry() throws {
    _ = NSApplication.shared
    let env = AppEnvironment.ephemeral(prefix: "MultiDisplayDetection")
    defer { env.cleanup() }
    let top = NSScreen.screens.first?.frame.maxY ?? 240
    let primary = CGRect(x: 0, y: top - 240, width: 320, height: 240)
    let image = try XCTUnwrap(RenderPipeline.bitmap(640, 480)?.makeImage())
    let edges = Edges(image)
    let window = DetectedWindow(
      pid: 9001, windowID: 101, layer: 0, bounds: CGRect(x: 80, y: 60, width: 160, height: 120),
      kind: .window)
    for frame in [
      primary.offsetBy(dx: 320, dy: 0), primary.offsetBy(dx: -320, dy: 0),
      primary.offsetBy(dx: 0, dy: 240), primary.offsetBy(dx: 0, dy: -240),
    ] {
      env.agent.detectedWindows = []
      let editor = Editor(image, frame, false, environment: env)
      env.agent.detectedWindows = [window]
      editor.cursor = CGPoint(
        x: (primary.midX - frame.minX) * editor.scale,
        y: (primary.midY - frame.minY) * editor.scale)
      // Re-run detection just as the asynchronous edge map becomes available.
      editor.edges = edges
      editor.detect()
      XCTAssertEqual(editor.detectedChoices, [DetectedChoice(rect: editor.full, kind: .screen)])

      // A spanning window should only be selectable on the display under the pointer.
      let spanning = DetectedWindow(
        pid: window.pid, windowID: 102, layer: 0,
        bounds: window.bounds.union(window.bounds.offsetBy(dx: frame.minX, dy: primary.minY - frame.minY)),
        kind: .window)
      env.agent.detectedWindows = [spanning]
      editor.detect()
      XCTAssertEqual(editor.detectedChoices, [DetectedChoice(rect: editor.full, kind: .screen)])
      editor.cursor = CGPoint(x: 320, y: 240)
      editor.axProbedCells[window.pid] = [editor.cellKey(for: editor.cursor)]
      editor.detect()
      let expected = CGRect(
        x: (spanning.bounds.minX - frame.minX) * editor.scale,
        y: (top - spanning.bounds.maxY - frame.minY) * editor.scale,
        width: spanning.bounds.width * editor.scale, height: spanning.bounds.height * editor.scale)
      XCTAssertEqual(editor.hoverChoice, DetectedChoice(rect: expected.intersection(editor.full), kind: .window))
    }
  }

  func testEdgeDetectionRejectsInvalidWindowClips() throws {
    let context = try XCTUnwrap(RenderPipeline.bitmap(320, 240))
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 80, y: 60, width: 160, height: 120))
    let edges = Edges(try XCTUnwrap(context.makeImage()))
    let center = CGPoint(x: 160, y: 120)
    XCTAssertFalse(edges.boxes(center).isEmpty)
    XCTAssertTrue(edges.boxes(CGPoint(x: CGFloat.infinity, y: 120)).isEmpty)
    XCTAssertTrue(edges.boxes(CGPoint(x: 160, y: CGFloat.nan)).isEmpty)
    for rect in [CGRect.null, .zero, .infinite, CGRect(x: 10, y: CGFloat.nan, width: 100, height: 60)] {
      XCTAssertTrue(edges.boxes(center, in: rect).isEmpty)
      XCTAssertFalse(edges.hasEdgeSupport(for: rect))
    }
  }

  @MainActor func testTabScopeContinuityAcrossMouseMovementAndSelectionReset() throws {
    _ = NSApplication.shared
    let env = AppEnvironment.ephemeral(prefix: "RegionContinuity")
    defer { env.cleanup() }
    // Keep both windows visible even on small CI displays, aligned to the Quartz origin.
    let top = NSScreen.screens.first?.frame.maxY ?? 956
    let screenFrame = CGRect(x: 0, y: top - 956, width: 1470, height: 956)
    let scale: CGFloat = 2
    let image = try XCTUnwrap(
      RenderPipeline.bitmap(Int(screenFrame.width * scale), Int(screenFrame.height * scale))?
        .makeImage())
    let editor = Editor(image, screenFrame, false, environment: env)

    // Left window (win1) and right window (win2) in Quartz top-down screen coordinates.
    let win1Quartz = CGRect(
      x: screenFrame.minX + 40, y: 80, width: 640, height: 600)
    let win2Quartz = CGRect(
      x: screenFrame.minX + 740, y: 80, width: 600, height: 500)
    let win1 = DetectedWindow(pid: 9001, windowID: 101, layer: 0, bounds: win1Quartz, kind: .window)
    let win2 = DetectedWindow(pid: 9002, windowID: 102, layer: 0, bounds: win2Quartz, kind: .window)
    env.agent.detectedWindows = [win1, win2]

    func toLocal(_ r: CGRect) -> CGRect {
      CGRect(
        x: (r.minX - screenFrame.minX) * scale, y: (top - r.maxY - screenFrame.minY) * scale,
        width: r.width * scale, height: r.height * scale)
    }
    let win1Local = toLocal(win1Quartz)
    let win2Local = toLocal(win2Quartz)
    let pane1Local = CGRect(
      x: win1Local.minX + 40, y: win1Local.minY + 40, width: 900, height: 900)
    let button1Local = CGRect(
      x: win1Local.minX + 120, y: win1Local.minY + 180, width: 160, height: 72)
    let button2Local = CGRect(
      x: win1Local.minX + 520, y: win1Local.minY + 380, width: 180, height: 72)

    editor.axCache[win1.pid] = [
      AXRegionSample(rect: button1Local, role: kAXButtonRole),
      AXRegionSample(rect: button2Local, role: kAXButtonRole),
      AXRegionSample(rect: pane1Local, role: kAXScrollAreaRole),
    ]
    let p1 = CGPoint(x: button1Local.midX, y: button1Local.midY)
    let p2 = CGPoint(x: button2Local.midX, y: button2Local.midY)
    let p1Win2 = CGPoint(x: win2Local.midX, y: win2Local.midY)
    editor.axProbedCells[win1.pid] = [editor.cellKey(for: p1), editor.cellKey(for: p2)]
    editor.axProbedCells[win2.pid] = [editor.cellKey(for: p1Win2)]

    func moveEvent(_ localPx: CGPoint) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: .mouseMoved, location: CGPoint(x: localPx.x / scale, y: localPx.y / scale),
          modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
          clickCount: 0, pressure: 0))
    }

    // 1. Hover button1 inside win1, press Tab until .element (button1) is selected.
    editor.cursor = p1
    editor.detect()
    while editor.hoverChoice.kind != .element {
      editor.cycleCandidate(step: 1)
    }
    XCTAssertEqual(editor.hover, button1Local)
    XCTAssertEqual(editor.preferredScope, .element)

    // 2. Move mouse to button2 inside the SAME window -> preserves .element scope and tracks button2!
    editor.mouseMoved(with: try moveEvent(p2))
    XCTAssertEqual(editor.hoverChoice.kind, .element)
    XCTAssertEqual(editor.hover, button2Local)

    // 3. Tab to .window (win1), move mouse back to p1 inside win1 -> stays on win1!
    while editor.hoverChoice.kind != .window {
      editor.cycleCandidate(step: 1)
    }
    XCTAssertEqual(editor.hover, win1Local)
    XCTAssertEqual(editor.preferredScope, .window)
    editor.mouseMoved(with: try moveEvent(p1))
    XCTAssertEqual(editor.hover, win1Local)

    // 4. Move mouse into win2 -> resets scope to .auto and switches to win2!
    editor.mouseMoved(with: try moveEvent(p1Win2))
    XCTAssertEqual(editor.preferredScope, .auto)
    XCTAssertEqual(editor.hover, win2Local)

    // 5. With an existing selection at win1, move cursor to win2 and press Tab -> clears selection & re-detects at win2!
    editor.selection = win1Local
    editor.cursor = p1Win2
    let tabEvent = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
        context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false,
        keyCode: 48))
    editor.keyDown(with: tabEvent)
    XCTAssertNil(editor.selection)
    XCTAssertEqual(editor.hover, editor.full)  // 1 step forward from win2Local -> screen
  }

  func testEdgesDetectsSubtleBorderedCardsAndRejectsScatteredTextNoise() throws {
    // 1. Subtle light-gray card (ΔL ≈ 40) + split pane touching clip left edge.
    let w = 400
    let h = 300
    let ctx = try XCTUnwrap(
      CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.setFillColor(NSColor(white: 0.94, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let cardRect = CGRect(x: 180, y: 50, width: 160, height: 120)
    ctx.setFillColor(NSColor(white: 0.78, alpha: 1).cgColor)
    ctx.fill(cardRect)
    // Left split divider at x = 140
    ctx.setFillColor(NSColor(white: 0.76, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 140, y: 0, width: 2, height: h))
    let edges = Edges(try XCTUnwrap(ctx.makeImage()))

    let foundCard = edges.boxes(CGPoint(x: 260, y: 110))
    XCTAssertTrue(foundCard.contains(where: { RegionDetector.nearlyEqual($0, cardRect, tolerance: 4) }))
    XCTAssertTrue(edges.hasEdgeSupport(for: cardRect))

    let clip = CGRect(x: 0, y: 0, width: 380, height: 300)
    let splitBoxes = edges.boxes(CGPoint(x: 70, y: 150), in: clip)
    XCTAssertTrue(splitBoxes.contains(where: { $0.minX <= 4 && abs($0.maxX - 141) <= 4 }))

    // 2. Scattered short text-like strokes should NOT produce false visual boxes.
    let noiseCtx = try XCTUnwrap(
      CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    noiseCtx.setFillColor(CGColor.white)
    noiseCtx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    noiseCtx.setFillColor(CGColor.black)
    for dx in stride(from: 60, through: 340, by: 28) {
      for dy in stride(from: 40, through: 260, by: 24) {
        noiseCtx.fill(CGRect(x: dx, y: dy, width: 6, height: 4))
      }
    }
    let noiseEdges = Edges(try XCTUnwrap(noiseCtx.makeImage()))
    XCTAssertNil(noiseEdges.box(CGPoint(x: 200, y: 150)))
    XCTAssertTrue(noiseEdges.boxes(CGPoint(x: 200, y: 150)).isEmpty)
  }

  func testVisualControlsWithoutAX() throws {
    let cases: [(canvasWidth: CGFloat, scale: CGFloat, tolerance: CGFloat)] = [
      (600, 1, 3),
      (600, 2, 3),
      (3440, 1, 5),
      (2560, 2, 7),
    ]
    for (canvasWidth, scale, tolerance) in cases {
      let transform = CGAffineTransform(scaleX: scale, y: scale)
      let window = CGRect(x: 10, y: 10, width: 580, height: 280).applying(transform)
      let full = CGRect(x: 0, y: 0, width: canvasWidth, height: 300).applying(transform)
      let context = try XCTUnwrap(RenderPipeline.bitmap(Int(full.width), Int(full.height)))
      context.setFillColor(CGColor.white)
      context.fill(full)
      context.setFillColor(CGColor.black)
      let controls = [
        CGRect(x: 50, y: 60, width: 86, height: 20),
        CGRect(x: 50, y: 160, width: 280, height: 28),
      ].map { $0.applying(transform) }
      for rect in controls {
        context.addPath(CGPath(roundedRect: rect, cornerWidth: 4 * scale, cornerHeight: 4 * scale, transform: nil))
        context.fillPath()
      }
      let edges = Edges(try XCTUnwrap(context.makeImage()))
      for rect in controls {
        let point = CGPoint(x: rect.midX, y: rect.midY)
        let boxes = edges.boxes(point, in: window)
        let found = edges.compactControls(in: boxes, window: window, scale: scale)
        let plan = RegionDetector.plan(
          cursor: point, full: full, scale: scale, preferScroll: false,
          primaryKind: .window, primaryRect: window, auxSubRect: nil, behindRects: [],
          axSamples: [], edgeBoxes: boxes, visualControls: found, scope: .element)
        let choice = plan.choices[plan.defaultIndex]
        XCTAssertEqual(choice.kind, .element)
        XCTAssertTrue(RegionDetector.nearlyEqual(choice.rect, rect, tolerance: tolerance))
      }
      XCTAssertTrue(
        edges.compactControls(
          in: [window, CGRect(x: 55, y: 100, width: 90, height: 20).applying(transform)], window: window, scale: scale
        ).isEmpty)
    }
  }

  func testRoundedCardsWidgetsAndPillsDetection() throws {
    func renderRoundedShape(
      width: Int, height: Int, rect: CGRect, cornerRadius: CGFloat
    ) throws -> Edges {
      let ctx = try XCTUnwrap(
        CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      ctx.setFillColor(NSColor(white: 0.94, alpha: 1).cgColor)
      ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
      ctx.setFillColor(NSColor(white: 0.78, alpha: 1).cgColor)
      let path = CGPath(
        roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
      ctx.addPath(path)
      ctx.fillPath()
      return Edges(try XCTUnwrap(ctx.makeImage()))
    }

    // 1. Large rounded card (320x220, R=48), probed both at center and near curved corner.
    let card = CGRect(x: 40, y: 40, width: 320, height: 220)
    let cardEdges = try renderRoundedShape(width: 440, height: 320, rect: card, cornerRadius: 48)
    XCTAssertTrue(cardEdges.hasEdgeSupport(for: card))
    let centerCard = cardEdges.boxes(CGPoint(x: card.midX, y: card.midY))
    XCTAssertTrue(centerCard.contains(where: { RegionDetector.nearlyEqual($0, card, tolerance: 6) }))
    let cornerProbe = CGPoint(x: card.minX + 26, y: card.maxY - 22)
    let cornerCard = cardEdges.boxes(cornerProbe)
    XCTAssertTrue(cornerCard.contains(where: { RegionDetector.nearlyEqual($0, card, tolerance: 6) }))

    // 2. Large rounded square widget (220x220, R=56).
    let widget = CGRect(x: 80, y: 50, width: 220, height: 220)
    let widgetEdges = try renderRoundedShape(
      width: 400, height: 320, rect: widget, cornerRadius: 56)
    XCTAssertTrue(widgetEdges.hasEdgeSupport(for: widget))
    let foundWidget = widgetEdges.boxes(CGPoint(x: widget.midX, y: widget.midY))
    XCTAssertTrue(
      foundWidget.contains(where: { RegionDetector.nearlyEqual($0, widget, tolerance: 6) }))

    // 3. Horizontal pill / capsule control (320x56, R=28), probed at center and inside left cap.
    let hPill = CGRect(x: 40, y: 120, width: 320, height: 56)
    let hPillEdges = try renderRoundedShape(width: 400, height: 300, rect: hPill, cornerRadius: 28)
    XCTAssertTrue(hPillEdges.hasEdgeSupport(for: hPill))
    let centerPill = hPillEdges.boxes(CGPoint(x: hPill.midX, y: hPill.midY))
    XCTAssertTrue(
      centerPill.contains(where: { RegionDetector.nearlyEqual($0, hPill, tolerance: 6) }))
    let capPill = hPillEdges.boxes(CGPoint(x: hPill.minX + 18, y: hPill.midY))
    XCTAssertTrue(capPill.contains(where: { RegionDetector.nearlyEqual($0, hPill, tolerance: 6) }))

    // 4. Vertical pill / capsule control (56x240, R=28).
    let vPill = CGRect(x: 170, y: 30, width: 56, height: 240)
    let vPillEdges = try renderRoundedShape(width: 400, height: 300, rect: vPill, cornerRadius: 28)
    XCTAssertTrue(vPillEdges.hasEdgeSupport(for: vPill))
    let foundVPill = vPillEdges.boxes(CGPoint(x: vPill.midX, y: vPill.midY))
    XCTAssertTrue(
      foundVPill.contains(where: { RegionDetector.nearlyEqual($0, vPill, tolerance: 6) }))

    // 5. Natural auto-target integration: AXGroup aligned with a large rounded card gets edgeConfirmed.
    let windowRect = CGRect(x: 0, y: 0, width: 1400, height: 1000)
    let largeCard = CGRect(x: 200, y: 200, width: 320, height: 220)
    let largeCardEdges = try renderRoundedShape(
      width: 1400, height: 1000, rect: largeCard, cornerRadius: 48)
    let confirmed = largeCardEdges.hasEdgeSupport(for: largeCard)
    XCTAssertTrue(confirmed)
    let plan = RegionDetector.plan(
      cursor: CGPoint(x: largeCard.midX, y: largeCard.midY),
      full: windowRect,
      scale: 2,
      preferScroll: false,
      primaryKind: .window,
      primaryRect: windowRect,
      auxSubRect: nil,
      behindRects: [],
      axSamples: [.init(rect: largeCard, role: kAXGroupRole, edgeConfirmed: confirmed)],
      edgeBoxes: [])
    XCTAssertEqual(plan.choices[plan.defaultIndex].rect, largeCard)
  }

  func testWebCardWithRichInternalTextButtonsAndScrollbar() throws {
    let w = 1200
    let h = 800
    let ctx = try XCTUnwrap(
      CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))

    // Warm beige webpage background.
    ctx.setFillColor(NSColor(srgbRed: 0.957, green: 0.945, blue: 0.922, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

    // Browser right scrollbar track & divider (151px right of card).
    ctx.setFillColor(NSColor(srgbRed: 0.98, green: 0.98, blue: 0.98, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 1175, y: 0, width: 25, height: h))
    ctx.setFillColor(NSColor(srgbRed: 0.90, green: 0.90, blue: 0.90, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 1174, y: 0, width: 1, height: h))

    // White rounded card with 1px warm-gray border.
    let card = CGRect(x: 160, y: 110, width: 864, height: 456)
    let cardPath = CGPath(roundedRect: card, cornerWidth: 28, cornerHeight: 28, transform: nil)
    ctx.setFillColor(NSColor(srgbRed: 0.988, green: 0.984, blue: 0.973, alpha: 1).cgColor)
    ctx.addPath(cardPath)
    ctx.fillPath()
    ctx.setStrokeColor(NSColor(srgbRed: 0.74, green: 0.72, blue: 0.67, alpha: 1).cgColor)
    ctx.setLineWidth(1.5)
    ctx.addPath(cardPath)
    ctx.strokePath()

    // Header app icon (112x112) + dense title & subtitle strokes.
    let iconPath = CGPath(
      roundedRect: CGRect(x: 202, y: 420, width: 112, height: 112),
      cornerWidth: 24, cornerHeight: 24, transform: nil)
    ctx.setFillColor(NSColor(srgbRed: 0.35, green: 0.45, blue: 0.96, alpha: 1).cgColor)
    ctx.addPath(iconPath)
    ctx.fillPath()

    ctx.setFillColor(NSColor(white: 0.12, alpha: 1).cgColor)
    for x in stride(from: 340, through: 840, by: 12) {
      ctx.fill(CGRect(x: x, y: 478, width: 6, height: 22))
      ctx.fill(CGRect(x: x, y: 438, width: 5, height: 14))
    }

    // Full-width blue CTA button with dense white glyph strokes inside.
    let blueBtn = CGRect(x: 202, y: 306, width: 780, height: 80)
    let btnPath = CGPath(roundedRect: blueBtn, cornerWidth: 16, cornerHeight: 16, transform: nil)
    ctx.setFillColor(NSColor(srgbRed: 0.14, green: 0.33, blue: 0.96, alpha: 1).cgColor)
    ctx.addPath(btnPath)
    ctx.fillPath()
    ctx.setFillColor(CGColor.white)
    for x in stride(from: 420, through: 760, by: 12) {
      ctx.fill(CGRect(x: x, y: 336, width: 5, height: 20))
    }

    // Full-width gray monospace code box with dense glyph strokes inside.
    let codeBox = CGRect(x: 202, y: 202, width: 780, height: 72)
    let codePath = CGPath(roundedRect: codeBox, cornerWidth: 14, cornerHeight: 14, transform: nil)
    ctx.setFillColor(NSColor(srgbRed: 0.92, green: 0.91, blue: 0.88, alpha: 1).cgColor)
    ctx.addPath(codePath)
    ctx.fillPath()
    ctx.setFillColor(NSColor(white: 0.18, alpha: 1).cgColor)
    for x in stride(from: 224, through: 940, by: 10) {
      ctx.fill(CGRect(x: x, y: 230, width: 4, height: 16))
    }

    // Bottom row of blue link glyph strokes.
    ctx.setFillColor(NSColor(srgbRed: 0.14, green: 0.33, blue: 0.96, alpha: 1).cgColor)
    for x in stride(from: 202, through: 680, by: 14) {
      ctx.fill(CGRect(x: x, y: 150, width: 6, height: 16))
    }

    let edges = Edges(try XCTUnwrap(ctx.makeImage()))
    let clip = CGRect(x: 0, y: 0, width: w, height: h)
    let probes = [
      CGPoint(x: 592, y: 346),  // Center of blue button
      CGPoint(x: 592, y: 238),  // Center of code box
      CGPoint(x: 592, y: 486),  // Over title text
      CGPoint(x: 592, y: 290),  // White gap between button and code box
      CGPoint(x: 420, y: 158),  // Over bottom links
    ]
    for pt in probes {
      let found = edges.boxes(pt, in: clip)
      XCTAssertTrue(
        found.contains(where: { RegionDetector.nearlyEqual($0, card, tolerance: 6) }),
        "Expected card at probe \(pt), got \(found)")
      XCTAssertFalse(
        found.contains(where: {
          $0.maxX > card.maxX + 16 && !($0.minX <= 2 && $0.maxX >= 1172 && $0.height >= 790)
        }),
        "Unexpected overhanging box at probe \(pt): \(found)")
      // Stacked same-width sibling controls (blueBtn + gap + codeBox) must NEVER merge into one box.
      XCTAssertFalse(
        found.contains(where: {
          abs($0.width - blueBtn.width) <= 12 && $0.height > 120 && $0.height < 300
        }),
        "Unexpected merged sibling box at probe \(pt): \(found)")
    }
    XCTAssertTrue(
      edges.boxes(probes[0], in: clip).contains(where: {
        RegionDetector.nearlyEqual($0, blueBtn, tolerance: 6)
      }))
    XCTAssertTrue(
      edges.boxes(probes[1], in: clip).contains(where: {
        RegionDetector.nearlyEqual($0, codeBox, tolerance: 6)
      }))

    // Visually bordered card wins auto-selection over invisible borderless parent AXSection.
    let windowRect = CGRect(x: 0, y: 0, width: w, height: h)
    let invisibleSection = CGRect(x: 0, y: 80, width: w, height: 540)
    let visualBoxes = edges.boxes(probes[3], in: clip)
    let plan = RegionDetector.plan(
      cursor: probes[3], full: windowRect, scale: 2, preferScroll: false,
      primaryKind: .window, primaryRect: windowRect, auxSubRect: nil, behindRects: [],
      axSamples: [.init(rect: invisibleSection, role: "AXSection", edgeConfirmed: false)],
      edgeBoxes: visualBoxes)
    XCTAssertTrue(
      RegionDetector.nearlyEqual(plan.choices[plan.defaultIndex].rect, card, tolerance: 6))
  }
}

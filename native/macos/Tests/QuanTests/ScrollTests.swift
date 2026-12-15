import AppKit
import XCTest

@testable import Quan

final class ScrollTests: XCTestCase {
  @MainActor func testScrollRoutingOnlyUsesTheSelectedWindow() throws {
    let window = ScrollTarget(
      pid: 12, window: 31, bounds: CGRect(x: 10, y: 10, width: 100, height: 80))
    let center = window.bounds.center
    var events = 0
    let driver = ScrollDriver(
      available: { _, _ in true },
      advance: { target, point, delta in
        XCTAssertEqual(target, window)
        XCTAssertEqual(point, center)
        XCTAssertEqual(delta, 30)
        events += 1
        return true
      })
    XCTAssertFalse(driver.send(nil, to: center, distance: 30))
    XCTAssertFalse(driver.send(window, to: center, distance: 0))
    XCTAssertTrue(driver.send(window, to: center, distance: 30))
    XCTAssertEqual(events, 1)
  }
  func testWindowRoutedPixelWheelRejectsOverlaysAndInvalidPoints() throws {
    let target = ScrollTarget(
      pid: 14, window: 37, bounds: CGRect(x: -780, y: 210, width: 300, height: 400))
    let point = target.bounds.center
    let event = try XCTUnwrap(target.wheelEvent(156, to: point, hitWindow: 37))
    XCTAssertEqual(event.type, .scrollWheel)
    XCTAssertEqual(event.location, point)
    XCTAssertTrue(event.flags.isEmpty)
    XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), -156)
    XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventIsContinuous), 1)
    XCTAssertEqual(event.getIntegerValueField(.eventTargetUnixProcessID), 14)
    XCTAssertNil(target.wheelEvent(156, to: point, hitWindow: 0))
    XCTAssertNil(target.wheelEvent(156, to: point, hitWindow: 38))
    XCTAssertNil(target.wheelEvent(156, to: .zero, hitWindow: 37))
    XCTAssertNil(target.wheelEvent(0, to: point, hitWindow: 37))
    XCTAssertNil(target.wheelEvent(-100, to: point, hitWindow: 37))
  }
  func testModesAndEnd() {
    var auto = ScrollRun(automatic: true)
    XCTAssertEqual(auto.consume(.duplicate), .wait)
    XCTAssertEqual(auto.consume(.duplicate), .wait)
    XCTAssertEqual(auto.consume(.duplicate), .manual)
    XCTAssertFalse(auto.automatic)
    XCTAssertEqual(auto.consume(.duplicate), .wait)
    XCTAssertEqual(auto.consume(.accepted(56)), .preview)
    for _ in 0..<2 { XCTAssertEqual(auto.consume(.uncertain), .wait) }
    XCTAssertEqual(auto.consume(.uncertain), .pause)
    auto = ScrollRun(automatic: true)
    XCTAssertEqual(auto.consume(.accepted(60)), .preview)
    for _ in 0..<2 { _ = auto.consume(.duplicate) }
    XCTAssertEqual(auto.consume(.duplicate), .finish)
    XCTAssertEqual(auto.consume(.limit), .limit)
  }
  func testManualRetriesAreBoundedAndNeverAdvanceTheAutomaticDriver() {
    var manual = ScrollRun(automatic: false)
    XCTAssertEqual(manual.consume(.uncertain), .wait)
    XCTAssertEqual(manual.consume(.accepted(99)), .preview)
    XCTAssertEqual(manual.consume(.uncertain), .wait)
    XCTAssertEqual(manual.consume(.duplicate), .wait)
    for _ in 0..<2 { XCTAssertEqual(manual.consume(.uncertain), .wait) }
    XCTAssertEqual(manual.consume(.uncertain), .pause)
    XCTAssertEqual(manual.accepted, 1)
    var auto = ScrollRun(automatic: true)
    XCTAssertEqual(auto.consume(.uncertain), .pause)
    XCTAssertFalse(auto.automatic)
  }
  func testWindowOnlyCaptureUsesLogicalCoordinatesAndKeepsPartialRegions() {
    let bounds = CGRect(x: -500, y: 190, width: 620, height: 472)
    let target = ScrollTarget(pid: 231, window: 987, bounds: bounds)
    XCTAssertEqual(target.containedWindow(at: bounds.center, size: bounds.size), 987)
    let small = CGSize(width: 100, height: 60)
    XCTAssertEqual(target.containedWindow(at: bounds.center, size: small), 987)
    XCTAssertNil(target.containedWindow(at: bounds.origin, size: small))
    XCTAssertNil(target.containedWindow(at: bounds.center, size: CGSize(width: 621, height: 472)))
  }
  func testCanvasIsIndependentOfLongImage() {
    onMain {
      _ = NSApplication.shared
      let area = CGRect(x: 0, y: 0, width: 800, height: 600)
      let source = RenderPipeline.bitmap(400, 24000)!.makeImage()!
      let e = Editor(source, area, false, document: ImageDocument(source: source, scale: 2))
      XCTAssertEqual(e.selection, source.pixelBounds)
      XCTAssertTrue(area.contains(e.bar))
      XCTAssertEqual(e.drawingRect.maxY, e.canvas!.viewport.maxY)
      let p = e.canvas!.viewport.center
      let before = e.canvas!.point(p)
      e.canvas?.zoom(by: 2, at: p)
      XCTAssertEqual(e.canvas!.point(p), before)
      XCTAssertEqual(e.session.document.scale, 2)
      XCTAssertEqual(e.scale, 1)
      XCTAssertEqual(e.crop()?.height, 24000)
    }
  }
  func testFrameAssembly() async {
    let a = FrameAssembler()
    let image = RenderPipeline.bitmap(100, 200)!.makeImage()!
    let ready = await a.start(image)
    let duplicate = await a.append(image)
    let preview = await a.preview()
    XCTAssertTrue(ready)
    XCTAssertEqual(duplicate, .duplicate)
    XCTAssertEqual(preview.1, 200)
    XCTAssertEqual(preview.2, 1)
    XCTAssertFalse(preview.3)
  }

  func testAdaptiveStepPlannerKeepsDefaultAndAdaptsToOvershootAndSlowViews() {
    var planner = ScrollStepPlanner(viewportPoints: 472)
    XCTAssertEqual(planner.current, 212)
    // Healthy AppKit scroll (212pt out of 400pt scrollable span = 53%): unchanged.
    planner.record(shiftPoints: 212, scrollablePoints: 400)
    XCTAssertEqual(planner.current, 212)

    // Overshoot / accelerated scroll (300pt out of 400pt = 75% > 65%): shrinks toward 45%.
    planner.record(shiftPoints: 300, scrollablePoints: 400)
    XCTAssertLessThan(planner.current, 212)
    XCTAssertGreaterThanOrEqual(planner.current, planner.minStep)

    // Explicit overshoot backoff returns reverse distance and halves step.
    let beforeBackoff = planner.current
    let reverse = planner.backoffForOvershoot()
    XCTAssertNotNil(reverse)
    XCTAssertLessThan(planner.current, beforeBackoff)

    // Consecutive tiny shifts (< 16% of span) grow step gently.
    var slow = ScrollStepPlanner(viewportPoints: 500)
    let initial = slow.current
    slow.record(shiftPoints: 30, scrollablePoints: 450)
    XCTAssertEqual(slow.current, initial)  // Wait for 2 consecutive tiny shifts
    slow.record(shiftPoints: 30, scrollablePoints: 450)
    XCTAssertGreaterThan(slow.current, initial)
  }

  func testBackwardScrollHandlingAndSignedWheelEvents() throws {
    var manual = ScrollRun(automatic: false)
    XCTAssertEqual(manual.consume(.uncertain), .wait)
    XCTAssertEqual(manual.consume(.backward), .wait)
    XCTAssertEqual(manual.missed, 0)

    let target = ScrollTarget(
      pid: 14, window: 37, bounds: CGRect(x: 100, y: 100, width: 300, height: 400))
    let up = try XCTUnwrap(target.signedWheelEvent(80, to: target.bounds.center, hitWindow: 37))
    XCTAssertEqual(up.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), 80)
    XCTAssertEqual(
      up.getIntegerValueField(.eventSourceUserData), ScrollTarget.syntheticWheelTag)
    XCTAssertNil(target.signedWheelEvent(0, to: target.bounds.center, hitWindow: 37))

    // Short selection (~66pt, e.g. a narrow banner) scales step proportionally instead of overshooting.
    let shortPlanner = ScrollStepPlanner(viewportPoints: 66)
    XCTAssertEqual(shortPlanner.current, 29)
    XCTAssertLessThan(shortPlanner.minStep, 16)
  }
}

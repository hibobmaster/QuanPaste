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

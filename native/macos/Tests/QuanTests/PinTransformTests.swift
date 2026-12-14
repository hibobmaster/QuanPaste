import AppKit
import XCTest

@testable import Quan

final class PinTransformTests: XCTestCase {
  func testTransformedPasteboardAndCrop() {
    onMain {
      _ = NSApplication.shared
      let c = RenderPipeline.bitmap(100, 60)!
      c.setFillColor(NSColor.red.cgColor)
      c.fill(CGRect(x: 0, y: 0, width: 50, height: 60))
      let img = NSImage(cgImage: c.makeImage()!, size: CGSize(width: 100, height: 60))
      app.pin(img)
      let pin = app.pins.last!.contentView as! Pin
      defer { pin.closePin() }
      let pb = NSPasteboard.withUniqueName()
      defer { pb.releaseGlobally() }
      pin.transform.flip = true
      XCTAssertEqual(
        NSBitmapImageRep(cgImage: pin.pixels!).colorAt(x: 80, y: 20)?.alphaComponent, 1)
      pin.transform.turn = 1
      pin.transform.effect = .gray
      pin.resize(CGSize(width: 60, height: 100))
      pin.copy(to: pb)
      let saved = NSImage(pasteboard: pb)!
      XCTAssertEqual(saved.size, CGSize(width: 60, height: 100))
      let original = pin.pixels!
      pin.cropRegion(CGRect(x: 5, y: 2, width: 42, height: 36), temporary: true)
      XCTAssertEqual(pin.pixels?.width, 42)
      pin.restoreSize()
      XCTAssertEqual(pin.pixels?.width, original.width)
      pin.cropRegion(CGRect(x: 6, y: 10, width: 30, height: 40), temporary: false)
      XCTAssertEqual(pin.pixels?.height, 40)
      XCTAssertEqual(pin.transform.effect, .normal)
      XCTAssertNil(pin.thumbnailFrame)
    }
  }
  func testResize() {
    let base = CGSize(width: 300, height: 150)
    XCTAssertEqual(PinTransform.size("50%", relativeTo: base), CGSize(width: 150, height: 75))
    XCTAssertEqual(PinTransform.size("20 x 40", relativeTo: base), CGSize(width: 20, height: 40))
    XCTAssertNil(PinTransform.size("nan%", relativeTo: base))
    XCTAssertNil(PinTransform.size("30000%", relativeTo: base))
  }
}

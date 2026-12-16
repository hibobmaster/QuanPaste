import AppKit
import XCTest

@testable import Quan

final class SuperCaptureTests: XCTestCase {
  func testExactModifiersAndCapsLock() {
    XCTAssertTrue(
      SuperCapture.matches([.maskShift, .maskAlternate, .maskAlphaShift], option: "⌥⇧"))
    XCTAssertFalse(SuperCapture.matches(.maskAlternate, option: "⌥⇧"))
    XCTAssertFalse(SuperCapture.matches([.maskCommand, .maskShift], option: "⇧"))
    XCTAssertFalse(SuperCapture.matches([], option: ""))
  }
  @MainActor func testQuickReleaseBeforeRetinaFrameAndClipping() throws {
    let frame = CGRect(x: -600, y: -100, width: 600, height: 450)
    let drag = CaptureDrag(
      display: 33, frame: frame,
      anchor: CaptureDrag.desktopPoint(CGPoint(x: -30, y: 640), mainTop: 900))
    XCTAssertFalse(drag.update(CGPoint(x: -31, y: 259), released: false))
    XCTAssertTrue(drag.update(CGPoint(x: -620, y: -140), released: true))
    XCTAssertFalse(drag.update(.zero, released: true))
    let image = try XCTUnwrap(RenderPipeline.bitmap(1200, 900)?.makeImage())
    let editor = Editor(image, frame, false)
    drag.present(in: editor)
    XCTAssertEqual(editor.selection, CGRect(x: 0, y: 0, width: 1140, height: 720))
    XCTAssertTrue(editor.barVisible)
  }
  @MainActor func testLiveSelectionAndClickThreshold() throws {
    let image = try XCTUnwrap(RenderPipeline.bitmap(300, 200)?.makeImage())
    let editor = Editor(image, image.pixelBounds, false)
    let click = CaptureDrag(display: 1, frame: image.pixelBounds, anchor: .zero)
    XCTAssertFalse(click.update(CGPoint(x: 1, y: 1), released: true))
    let drag = CaptureDrag(display: 1, frame: image.pixelBounds, anchor: CGPoint(x: 1, y: 2))
    XCTAssertTrue(drag.update(CGPoint(x: 13, y: 12), released: false))
    drag.present(in: editor)
    XCTAssertFalse(editor.barVisible)
    XCTAssertFalse(drag.update(CGPoint(x: 101, y: 32), released: true))
    XCTAssertEqual(editor.selection, CGRect(x: 1, y: 2, width: 100, height: 30))
    XCTAssertTrue(editor.barVisible)
  }
}

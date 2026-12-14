import CoreGraphics
import XCTest

@testable import Quan

final class StitchTests: XCTestCase {
  func page(
    _ offset: Int, height: Int = 200, width: Int = 140, top: Int = 16, foot: Int = 14,
    dynamic: Bool = false
  ) -> CGImage {
    let c = RenderPipeline.bitmap(width, height)!
    let p = c.data!.assumingMemoryBound(to: UInt8.self)
    for row in 0..<height {
      let y = row < top ? -1 : row >= height - foot ? -2 : offset + row
      var state = UInt32(truncatingIfNeeded: (y + 10) * 826_567_321)
      for x in 0..<width {
        state = 1_664_525 &* state &+ 1_013_904_223
        let i = row * c.bytesPerRow + x * 4
        let b = UInt8(state >> 24)
        p[i] = dynamic && x < 2 ? 200 : b
        p[i + 1] = b
        p[i + 2] = b
        p[i + 3] = 255
      }
    }
    return c.makeImage()!
  }
  func assertPixels(_ a: CGImage, _ b: CGImage) {
    XCTAssertEqual(a.width, b.width)
    XCTAssertEqual(a.height, b.height)
    guard a.width == b.width, a.height == b.height else { return }
    let left = a.dataProvider!.data!
    let right = b.dataProvider!.data!
    defer { withExtendedLifetime((left, right)) {} }
    let actual = CFDataGetBytePtr(left)!
    let expected = CFDataGetBytePtr(right)!
    for row in 0..<a.height {
      if memcmp(actual + row * a.bytesPerRow, expected + row * b.bytesPerRow, a.width * 4) != 0 {
        XCTFail("Mismatch at row \(row)")
        break
      }
    }
  }
  func testFixedHeaderFooterUndoAndDuplicate() throws {
    var stitch = try XCTUnwrap(VerticalStitcher(page(0)))
    XCTAssertEqual(stitch.append(page(0)), .duplicate)
    for (offset, d) in [(96, 96), (172, 76), (189, 17), (284, 95)] {
      XCTAssertEqual(stitch.append(page(offset)), .accepted(d))
      assertPixels(try XCTUnwrap(stitch.image()), page(0, height: 200 + offset))
    }
    XCTAssertEqual(stitch.image(previewHeight: 100)?.height, 100)
    stitch.undo()
    XCTAssertFalse(stitch.canUndo)
    assertPixels(try XCTUnwrap(stitch.image()), page(0, height: 389))
  }
  func testJumpLimitAndDynamicMargin() throws {
    var stitch = try XCTUnwrap(VerticalStitcher(page(0), maxPixels: 140 * 300))
    XCTAssertEqual(stitch.append(page(4000)), .uncertain)
    XCTAssertEqual(stitch.append(page(100, dynamic: true)), .accepted(100))
    XCTAssertEqual(stitch.append(page(200, dynamic: true)), .limit)
    XCTAssertEqual(stitch.height, 300)
    XCTAssertEqual(stitch.append(page(220, width: 141)), .uncertain)
    XCTAssertNil(VerticalStitcher(page(0), maxPixels: 100))
  }
}

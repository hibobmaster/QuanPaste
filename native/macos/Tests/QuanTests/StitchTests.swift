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

extension StitchTests {
  @MainActor func testRepeatedTextAndLargeStationaryChrome() throws {
    let page = try VerificationPage(width: 700, height: 4000)
    for (top, bottom) in [(0, 0), (53, 33), (130, 55)] {
      let viewport = 560
      func frame(_ offset: Int) throws -> CGImage {
        try page.frame(offset, height: viewport, top: top, bottom: bottom)
      }
      var stitch = try XCTUnwrap(VerticalStitcher(try frame(0)))
      var offset = 0
      for delta in [252, 247, 235, 94, 107, 240, 229, 235, 15, 3] {
        offset += delta
        let result = stitch.append(try frame(offset))
        XCTAssertEqual(
          result, .accepted(delta), "Header \(top), footer \(bottom) at offset \(offset)")
        guard result == .accepted(delta) else { break }
        assertPixels(
          try XCTUnwrap(stitch.image()),
          try page.frame(0, height: viewport + offset, top: top, bottom: bottom))
      }
    }
  }
  func testTallHeaderAndLargeJump() throws {
    var stitch = try XCTUnwrap(VerticalStitcher(page(0, top: 50, foot: 23)))
    XCTAssertEqual(stitch.append(page(90, top: 50, foot: 23)), .accepted(90))
    assertPixels(try XCTUnwrap(stitch.image()), page(0, height: 290, top: 50, foot: 23))
  }
}

extension StitchTests {
  func testSmallAnimatedCaretDoesNotKeepCaptureWaiting() throws {
    let source = page(0, height: 600, width: 700)
    let c = try XCTUnwrap(RenderPipeline.bitmap(700, 600))
    c.draw(source, in: source.pixelBounds)
    c.setFillColor(CGColor.black)
    c.fill(CGRect(x: 143, y: 156, width: 3, height: 28))
    var stitch = try XCTUnwrap(VerticalStitcher(source))
    XCTAssertEqual(stitch.append(try XCTUnwrap(c.makeImage())), .duplicate)
    XCTAssertEqual(stitch.append(page(1, height: 600, width: 700)), .accepted(1))
  }
}

extension StitchTests {
  @MainActor func testLiveWindowDimensions() throws {
    for s in [1, 2, 3] {
      let page = try VerificationPage(
        width: 560 * s, height: (348 + 3 * 156) * s, density: CGFloat(s))
      func frame(_ offset: Int) throws -> CGImage {
        try page.frame(offset, height: 348 * s, top: 28 * s, bottom: 18 * s)
      }
      var stitch = try XCTUnwrap(VerticalStitcher(try frame(0)))
      for i in 1...3 {
        XCTAssertEqual(
          stitch.append(try frame(i * 156 * s)), .accepted(156 * s), "row \(i), scale \(s)")
      }
    }
  }
}

import CoreGraphics
import QuanVerification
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

  @MainActor func testFixedLeftAndRightSidebarsAlignAccurately() throws {
    let page = try VerificationPage(width: 720, height: 2600)
    func frameWithSidebar(_ offset: Int, leftSidebar: Int, rightSidebar: Int) throws -> CGImage {
      let base = try page.frame(offset, height: 480, top: 24, bottom: 16)
      let c = try XCTUnwrap(RenderPipeline.bitmap(720, 480))
      c.draw(base, in: base.pixelBounds)
      // Draw static textured sidebar (simulating Slack/Notion/Notes/VS Code navigation pane).
      func drawSidebar(x: CGFloat, w: CGFloat) {
        guard w > 0 else { return }
        c.setFillColor(CGColor(srgbRed: 0.14, green: 0.16, blue: 0.20, alpha: 1))
        c.fill(CGRect(x: x, y: 0, width: w, height: 480))
        for i in 0..<10 {
          c.setFillColor(CGColor(srgbRed: 0.78, green: 0.82, blue: 0.88, alpha: 1))
          c.fill(CGRect(x: x + 16, y: CGFloat(24 + i * 44), width: w - 42, height: 14))
        }
      }
      drawSidebar(x: 0, w: CGFloat(leftSidebar))
      drawSidebar(x: CGFloat(720 - rightSidebar), w: CGFloat(rightSidebar))
      return try XCTUnwrap(c.makeImage())
    }

    for (left, right) in [(216, 0), (0, 180)] {
      var stitch = try XCTUnwrap(
        VerticalStitcher(try frameWithSidebar(0, leftSidebar: left, rightSidebar: right)))
      var offset = 0
      for delta in [180, 175, 190, 140, 85] {
        offset += delta
        let outcome = stitch.append(
          try frameWithSidebar(offset, leftSidebar: left, rightSidebar: right))
        XCTAssertEqual(outcome, .accepted(delta), "Sidebar (\(left), \(right)) at offset \(offset)")
      }
      XCTAssertEqual(stitch.height, 480 + offset)
      // Verify stationary sidebar items are NOT duplicated in the middle of the stitched image.
      let result = try XCTUnwrap(stitch.image())
      let data = try XCTUnwrap(result.dataProvider?.data)
      let ptr = try XCTUnwrap(CFDataGetBytePtr(data))
      let sampleX = left > 0 ? 40 : (720 - right + 40)
      var middleBrightRows = 0
      // Middle region well below first frame and well above final frame footer must be uniform
      // sidebar background (~0.14 gray = ~36), with zero repeated bright menu bars (~200).
      for y in 480..<(result.height - 160) {
        let p = y * result.bytesPerRow + sampleX * 4
        if ptr[p] > 100 { middleBrightRows += 1 }
      }
      XCTAssertEqual(
        middleBrightRows, 0,
        "Stationary sidebar (\(left), \(right)) must not repeat menu items in middle")
    }
  }

  @MainActor func testCodexStyleSidebarPreservesTopMenuCleanMiddleAndBottomFooter() throws {
    let page = try VerificationPage(width: 720, height: 2600)
    func codexFrame(_ offset: Int) throws -> CGImage {
      let base = try page.frame(offset, height: 500, top: 32, bottom: 24)
      let c = try XCTUnwrap(RenderPipeline.bitmap(720, 500))
      c.draw(base, in: base.pixelBounds)
      // Left sidebar (x: 0..<180): light gray bg, 1px divider, top menu items, bottom profile bar.
      c.setFillColor(CGColor(srgbRed: 0.96, green: 0.96, blue: 0.96, alpha: 1))
      c.fill(CGRect(x: 0, y: 0, width: 179, height: 500))
      c.setFillColor(CGColor(srgbRed: 0.85, green: 0.85, blue: 0.85, alpha: 1))
      c.fill(CGRect(x: 179, y: 0, width: 1, height: 500))
      // Top menu items (top-down y: 30..240 -> bottom-up y: 260..470).
      c.setFillColor(CGColor(srgbRed: 0.18, green: 0.18, blue: 0.22, alpha: 1))
      for i in 0..<6 {
        c.fill(CGRect(x: 18, y: CGFloat(440 - i * 32), width: 120, height: 12))
      }
      // Bottom profile badge (bottom-up y: 12..34 -> top-down y: 466..488).
      c.setFillColor(CGColor(srgbRed: 0.95, green: 0.45, blue: 0.15, alpha: 1))
      c.fillEllipse(in: CGRect(x: 18, y: 12, width: 22, height: 22))
      return try XCTUnwrap(c.makeImage())
    }
    var stitch = try XCTUnwrap(VerticalStitcher(try codexFrame(0)))
    var offset = 0
    for delta in [190, 185, 195, 175] {
      offset += delta
      XCTAssertEqual(stitch.append(try codexFrame(offset)), .accepted(delta))
    }
    let result = try XCTUnwrap(stitch.image())
    XCTAssertEqual(result.height, 500 + offset)
    let data = try XCTUnwrap(result.dataProvider?.data)
    let ptr = try XCTUnwrap(CFDataGetBytePtr(data))
    // 1. Top menu item exists at top (top-down y ≈ 52, x = 40 -> dark text).
    let topPixel = ptr[52 * result.bytesPerRow + 40 * 4]
    XCTAssertLessThan(topPixel, 80, "Top sidebar menu must be preserved once at top")
    // 2. Middle extended area has ZERO repeated dark menu items or orange badges.
    var repeatedArtifacts = 0
    for y in 420..<(result.height - 60) {
      let r = ptr[y * result.bytesPerRow + 28 * 4]
      let g = ptr[y * result.bytesPerRow + 28 * 4 + 1]
      if r < 220 || g < 220 { repeatedArtifacts += 1 }
    }
    XCTAssertEqual(repeatedArtifacts, 0, "Middle sidebar must be clean unbroken background")
    // 3. Bottom orange profile avatar exists once at the very bottom (top-down y ≈ height - 23).
    let botRow = (result.height - 23) * result.bytesPerRow + 28 * 4
    XCTAssertGreaterThan(ptr[botRow], 200, "Bottom profile badge red channel")
    XCTAssertLessThan(ptr[botRow + 2], 80, "Bottom profile badge blue channel")
    // 4. Default contentSelection auto-trims the gray sidebar right at the divider (~180).
    let selection = try XCTUnwrap(stitch.contentSelection())
    XCTAssertEqual(selection.height, CGFloat(result.height))
    XCTAssertTrue((175...190).contains(Int(selection.minX)), "Unexpected crop minX: \(selection.minX)")
    XCTAssertEqual(Int(selection.maxX), 720)
  }

  @MainActor func testLightModeThinSidebarWithSubtleDividerAndWhiteGutterAutoCropsAtDivider() throws {
    let page = try VerificationPage(width: 900, height: 2600)
    func lightCodexFrame(_ offset: Int, glitch: Bool = false) throws -> CGImage {
      // Scrolling content starts at x = 280 (leaving a wide white gutter x = 180..<280).
      let raw = try page.frame(offset, height: 500, top: 32, bottom: 24)
      let c = try XCTUnwrap(RenderPipeline.bitmap(900, 500))
      c.setFillColor(CGColor.white)
      c.fill(CGRect(x: 0, y: 0, width: 900, height: 500))
      if let content = raw.cropping(to: CGRect(x: 280, y: 0, width: 620, height: 500)) {
        c.draw(content, in: CGRect(x: 280, y: 0, width: 620, height: 500))
      }
      // Subtle #F9F9F9 (249/255) sidebar on left (0..<180) directly adjacent to #FFFFFF gutter.
      c.setFillColor(CGColor(srgbRed: 249.0 / 255, green: 249.0 / 255, blue: 249.0 / 255, alpha: 1))
      c.fill(CGRect(x: 0, y: 0, width: 180, height: 500))
      // Very thin light-mode sidebar text occupying only a narrow strip (x = 18..58).
      c.setFillColor(CGColor(srgbRed: 0.32, green: 0.32, blue: 0.35, alpha: 1))
      for i in 0..<8 {
        c.fill(CGRect(x: 18, y: CGFloat(430 - i * 28), width: 38, height: 4))
      }
      // Simulate a 1-frame transient hover highlight inside the sidebar on one transition.
      if glitch {
        c.setFillColor(CGColor(srgbRed: 0.85, green: 0.85, blue: 0.88, alpha: 1))
        c.fill(CGRect(x: 10, y: 310, width: 140, height: 22))
      }
      return try XCTUnwrap(c.makeImage())
    }
    var stitch = try XCTUnwrap(VerticalStitcher(try lightCodexFrame(0)))
    var offset = 0
    for (idx, delta) in [180, 185, 175, 190, 160].enumerated() {
      offset += delta
      XCTAssertEqual(
        stitch.append(try lightCodexFrame(offset, glitch: idx == 2)), .accepted(delta))
    }
    // Even with thin light-mode font, subtle 249->255 divider, wide white gutter, and a
    // 1-frame sidebar hover glitch, sidebar detection triggers and crops right at x ≈ 180
    // (preserving the white gutter 180..280 cleanly instead of cutting tightly at 280).
    let selection = try XCTUnwrap(stitch.contentSelection())
    XCTAssertTrue(
      (176...186).contains(Int(selection.minX)),
      "Expected crop at subtle 249->255 sidebar divider (~180), got \(selection.minX)")
    XCTAssertEqual(Int(selection.maxX), 900)
    // Verify plain pages without a sidebar return nil contentSelection.
    var plain = try XCTUnwrap(VerticalStitcher(page.frame(0, height: 420, top: 20, bottom: 20)))
    XCTAssertEqual(plain.append(try page.frame(150, height: 420, top: 20, bottom: 20)), .accepted(150))
    XCTAssertNil(plain.contentSelection())
  }

  @MainActor func testScrollingWindowWithTransparentRoundedCornersAndSidebarPreservesAllFourCorners()
    throws
  {
    let page = try VerificationPage(width: 720, height: 2200)
    func roundedWindowFrame(_ offset: Int) throws -> CGImage {
      let base = try page.frame(offset, height: 480, top: 28, bottom: 24)
      let c = try XCTUnwrap(RenderPipeline.bitmap(720, 480))
      // Clip the entire frame to a macOS-style rounded window with transparent exterior corners.
      let clip = CGPath(
        roundedRect: CGRect(x: 0, y: 0, width: 720, height: 480), cornerWidth: 24, cornerHeight: 24,
        transform: nil)
      c.addPath(clip)
      c.clip()
      c.draw(base, in: base.pixelBounds)
      c.setFillColor(CGColor(srgbRed: 0.96, green: 0.96, blue: 0.96, alpha: 1))
      c.fill(CGRect(x: 0, y: 0, width: 179, height: 480))
      c.setFillColor(CGColor(srgbRed: 0.85, green: 0.85, blue: 0.85, alpha: 1))
      c.fill(CGRect(x: 179, y: 0, width: 1, height: 480))
      c.setFillColor(CGColor(srgbRed: 0.2, green: 0.2, blue: 0.24, alpha: 1))
      for i in 0..<6 {
        c.fill(CGRect(x: 20, y: CGFloat(420 - i * 32), width: 110, height: 10))
      }
      return try XCTUnwrap(c.makeImage())
    }
    var stitch = try XCTUnwrap(VerticalStitcher(try roundedWindowFrame(0)))
    var offset = 0
    for delta in [180, 175, 190] {
      offset += delta
      XCTAssertEqual(stitch.append(try roundedWindowFrame(offset)), .accepted(delta))
    }
    let result = try XCTUnwrap(stitch.image())
    let rep = NSBitmapImageRep(cgImage: result)
    // All four outer corners must remain cleanly transparent after stitching & sidebar compositing.
    for (x, y) in [(0, 0), (result.width - 1, 0), (0, result.height - 1), (result.width - 1, result.height - 1)] {
      XCTAssertEqual(
        rep.colorAt(x: x, y: y)?.alphaComponent, 0, "Stitched corner (\(x),\(y)) must be clear")
    }
    // Middle left/right edges remain completely opaque.
    XCTAssertEqual(rep.colorAt(x: 0, y: result.height / 2)?.alphaComponent, 1)
    XCTAssertEqual(rep.colorAt(x: result.width - 1, y: result.height / 2)?.alphaComponent, 1)
  }

  @MainActor func testTranslucentFrostedStickyHeaderAndFooter() throws {
    let page = try VerificationPage(width: 680, height: 2400)
    func frostedFrame(_ offset: Int) throws -> CGImage {
      let raw = try page.frame(offset, height: 500, top: 0, bottom: 0)
      let c = try XCTUnwrap(RenderPipeline.bitmap(680, 500))
      c.draw(raw, in: raw.pixelBounds)
      // Simulate translucent frosted-glass sticky header (64px) and footer (40px)
      // whose pixels vary slightly with underlying scrolled content.
      let tint = CGFloat(180 + (offset * 7) % 40) / 255.0
      c.setFillColor(CGColor(srgbRed: tint, green: tint, blue: 0.92, alpha: 0.72))
      c.fill(CGRect(x: 0, y: 500 - 64, width: 680, height: 64))
      c.setFillColor(CGColor(srgbRed: 0.12, green: 0.12, blue: 0.16, alpha: 0.85))
      c.fill(CGRect(x: 24, y: 500 - 42, width: 220, height: 18))
      c.setFillColor(CGColor(srgbRed: 0.88, green: tint, blue: 0.90, alpha: 0.72))
      c.fill(CGRect(x: 0, y: 0, width: 680, height: 40))
      return try XCTUnwrap(c.makeImage())
    }
    var stitch = try XCTUnwrap(VerticalStitcher(try frostedFrame(0)))
    var offset = 0
    for delta in [170, 165, 180, 130, 95] {
      offset += delta
      XCTAssertEqual(stitch.append(try frostedFrame(offset)), .accepted(delta))
    }
    XCTAssertEqual(stitch.height, 500 + offset)
  }

  @MainActor func testFloatingOverlayButtonDoesNotBreakAlignment() throws {
    let page = try VerificationPage(width: 680, height: 2200)
    func frameWithFAB(_ offset: Int) throws -> CGImage {
      let base = try page.frame(offset, height: 480, top: 32, bottom: 20)
      let c = try XCTUnwrap(RenderPipeline.bitmap(680, 480))
      c.draw(base, in: base.pixelBounds)
      // Floating button (~8% of width) fixed over scrolling content.
      c.setFillColor(CGColor(srgbRed: 0.15, green: 0.45, blue: 0.95, alpha: 1))
      c.fillEllipse(in: CGRect(x: 680 - 74, y: 42, width: 52, height: 52))
      return try XCTUnwrap(c.makeImage())
    }
    var stitch = try XCTUnwrap(VerticalStitcher(try frameWithFAB(0)))
    var offset = 0
    for delta in [180, 170, 195, 120] {
      offset += delta
      XCTAssertEqual(stitch.append(try frameWithFAB(offset)), .accepted(delta))
    }
    XCTAssertEqual(stitch.height, 480 + offset)
  }

  @MainActor func testManyConsecutiveSmallScrollsNeverDriftSeamToBottom() throws {
    let page = try VerificationPage(width: 600, height: 2000)
    func frame(_ offset: Int) throws -> CGImage {
      try page.frame(offset, height: 420, top: 44, bottom: 28)
    }
    var stitch = try XCTUnwrap(VerticalStitcher(try frame(0)))
    var offset = 0
    // 25 consecutive small manual scrolls (10px each), followed by a large 160px jump.
    let deltas = Array(repeating: 10, count: 25) + [160, 140, 12, 150]
    for delta in deltas {
      offset += delta
      XCTAssertEqual(stitch.append(try frame(offset)), .accepted(delta), "at offset \(offset)")
    }
    assertPixels(
      try XCTUnwrap(stitch.image()),
      try page.frame(0, height: 420 + offset, top: 44, bottom: 28))
  }

  func testUpwardScrollReturnsBackwardAndMultiStepUndo() throws {
    var stitch = try XCTUnwrap(VerticalStitcher(page(0), maxUndo: 5))
    var offset = 0
    let steps = [80, 70, 60, 50]
    for d in steps {
      offset += d
      XCTAssertEqual(stitch.append(page(offset)), .accepted(d))
    }
    // Scrolling slightly upward returns .backward rather than .uncertain.
    XCTAssertEqual(stitch.append(page(offset - 35)), .backward)
    XCTAssertEqual(stitch.undoCount, 4)

    // Multi-step undo restores each previous height and exact pixels.
    for d in steps.reversed() {
      stitch.undo()
      offset -= d
      XCTAssertEqual(stitch.height, 200 + offset)
      assertPixels(try XCTUnwrap(stitch.image()), page(0, height: 200 + offset))
    }
    XCTAssertFalse(stitch.canUndo)
  }

  @MainActor func testSettledDetectionDistinguishesLocalAnimationFromScrollMotion() throws {
    let page = try VerificationPage(width: 680, height: 1200)
    let base = try page.frame(0, height: 500, top: 20, bottom: 16)
    let scrolled = try page.frame(6, height: 500, top: 20, bottom: 16)

    // Small animated GIF / spinner in one corner while page is stationary.
    let c = try XCTUnwrap(RenderPipeline.bitmap(680, 500))
    c.draw(base, in: base.pixelBounds)
    c.setFillColor(CGColor(srgbRed: 0.9, green: 0.2, blue: 0.2, alpha: 1))
    c.fill(CGRect(x: 560, y: 40, width: 64, height: 64))
    let animated = try XCTUnwrap(c.makeImage())

    let baseLines = try XCTUnwrap(ScanLines(base))
    let scrolledLines = try XCTUnwrap(ScanLines(scrolled))
    let animatedLines = try XCTUnwrap(ScanLines(animated))

    XCTAssertTrue(baseLines.isSettled(animatedLines))
    XCTAssertFalse(baseLines.isSettled(scrolledLines))
  }

  func testTailPreviewRemainsReadableOnTallCaptures() throws {
    var stitch = try XCTUnwrap(VerticalStitcher(page(0, height: 300, width: 320)))
    for i in 1...15 {
      XCTAssertEqual(stitch.append(page(i * 120, height: 300, width: 320)), .accepted(120))
    }
    XCTAssertEqual(stitch.height, 2100)
    let preview = try XCTUnwrap(stitch.tailPreview(maxWidth: 348, maxHeight: 320))
    // Full-image scaling would shrink width to ~53px; tailPreview keeps it readable.
    XCTAssertEqual(preview.width, 320)
    XCTAssertEqual(preview.height, 300)
  }
}

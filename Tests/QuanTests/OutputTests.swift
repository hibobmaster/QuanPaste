import AppKit
import XCTest

@testable import Quan

final class OutputTests: XCTestCase {
  func testWhiteboardTransparencyAndFrame() {
    onMain {
      _ = NSApplication.shared
      let c = RenderPipeline.bitmap(140, 100)!
      c.setFillColor(CGColor.black)
      c.fill(CGRect(x: 0, y: 0, width: 140, height: 100))
      let base = c.makeImage()!
      let e = Editor(base, base.pixelBounds, false)
      e.changeBoard(.white)
      XCTAssertEqual(NSBitmapImageRep(cgImage: e.image).colorAt(x: 5, y: 5)?.redComponent, 1)
      e.changeBoard(.clear)
      XCTAssertEqual(NSBitmapImageRep(cgImage: e.image).colorAt(x: 5, y: 5)?.alphaComponent, 0)
      e.changeBoard(.original)
      XCTAssertTrue(e.image === base)
      var style = FrameStyle()
      style.border = 4
      style.radius = 20
      style.shadow = true
      let framed = style.render(base)!
      XCTAssertEqual(framed.width, 188)
      XCTAssertEqual(framed.height, 148)
      let pixels = NSBitmapImageRep(cgImage: framed)
      XCTAssertEqual(pixels.colorAt(x: 94, y: 74)?.alphaComponent, 1)
      XCTAssertEqual(pixels.colorAt(x: 0, y: 0)?.alphaComponent, 0)
    }
  }
  func testQuickExportAndFormatLimit() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let config = Export(format: "WEBP", quality: 90, lossy: false, directory: root)
    let image = RenderPipeline.bitmap(1, 16400)!.makeImage()!
    let store = Store(root)
    let a = try await store.quickSave(image, config)
    let b = try await store.quickSave(image, config)
    XCTAssertNotEqual(a, b)
    XCTAssertEqual(b.pathExtension, "png")
    XCTAssertEqual(try Codec.read(a).height, 16400)
  }

  func testWindowCornerTargetDetectionAndOcclusion() {
    let display = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let target = ScrollTarget(pid: 10, window: 100, bounds: CGRect(x: 100, y: 80, width: 600, height: 400))
    let frontOtherApp = ScrollTarget(pid: 20, window: 200, bounds: CGRect(x: 50, y: 50, width: 200, height: 200))
    let scale: CGFloat = 2
    // AppKit bottom-left physical pixel rect corresponding to full `target.bounds`.
    let fullSel = CGRect(
      x: 100 * scale, y: (900 - (80 + 400)) * scale, width: 600 * scale, height: 400 * scale)
    XCTAssertEqual(
      WindowCornerMask.targetWindow(
        for: fullSel, displayFrame: display, primaryMaxY: 900, scale: scale, windows: [target]),
      target)
    // Top half of window touches top-left & top-right corners -> still matched.
    let topHalf = CGRect(
      x: fullSel.minX, y: fullSel.midY, width: fullSel.width, height: fullSel.height / 2)
    XCTAssertEqual(
      WindowCornerMask.targetWindow(
        for: topHalf, displayFrame: display, primaryMaxY: 900, scale: scale, windows: [target]),
      target)
    // Interior crop touching zero window corners -> nil.
    let inner = fullSel.insetBy(dx: 40, dy: 40)
    XCTAssertNil(
      WindowCornerMask.targetWindow(
        for: inner, displayFrame: display, primaryMaxY: 900, scale: scale, windows: [target]))
    // Occluded in front by another app -> nil.
    XCTAssertNil(
      WindowCornerMask.targetWindow(
        for: fullSel, displayFrame: display, primaryMaxY: 900, scale: scale,
        windows: [frontOtherApp, target]))
  }

  func testWindowCornerMaskClearsWallpaperCornersAndPreservesInterior() throws {
    let w = 240, h = 180
    // Simulate a display capture: bright green desktop wallpaper behind a dark rounded window.
    let flatCtx = try XCTUnwrap(RenderPipeline.bitmap(w, h))
    flatCtx.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
    flatCtx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let windowPath = CGPath(
      roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: 28, cornerHeight: 28,
      transform: nil)
    flatCtx.addPath(windowPath)
    flatCtx.setFillColor(CGColor(srgbRed: 0.15, green: 0.2, blue: 0.3, alpha: 1))
    flatCtx.fillPath()
    let flat = try XCTUnwrap(flatCtx.makeImage())

    // Simulate desktopIndependentWindow capture: transparent corners, opaque rounded window.
    let maskCtx = try XCTUnwrap(RenderPipeline.bitmap(w, h))
    maskCtx.addPath(windowPath)
    maskCtx.setFillColor(CGColor(srgbRed: 0.15, green: 0.2, blue: 0.3, alpha: 1))
    maskCtx.fillPath()
    let mask = try XCTUnwrap(maskCtx.makeImage())

    let cleaned = try XCTUnwrap(WindowCornerMask.apply(to: flat, mask: mask, scale: 2))
    let rep = NSBitmapImageRep(cgImage: cleaned)
    // All four extreme corners must be completely transparent (wallpaper removed).
    for (x, y) in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)] {
      XCTAssertEqual(rep.colorAt(x: x, y: y)?.alphaComponent, 0, "Corner (\(x),\(y)) must be clear")
    }
    // Interior remains completely opaque and identical to the original capture.
    let expectedCenter = try XCTUnwrap(
      NSBitmapImageRep(cgImage: flat).colorAt(x: w / 2, y: h / 2)?.usingColorSpace(.sRGB))
    let center = try XCTUnwrap(rep.colorAt(x: w / 2, y: h / 2)?.usingColorSpace(.sRGB))
    XCTAssertEqual(center.alphaComponent, 1, accuracy: 0.01)
    XCTAssertEqual(center.blueComponent, expectedCenter.blueComponent, accuracy: 0.01)

    // Borderless square window must remain completely untouched.
    let squareCtx = try XCTUnwrap(RenderPipeline.bitmap(w, h))
    squareCtx.setFillColor(CGColor.white)
    squareCtx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let square = try XCTUnwrap(squareCtx.makeImage())
    let untouched = try XCTUnwrap(WindowCornerMask.apply(to: flat, mask: square, scale: 2))
    XCTAssertEqual(NSBitmapImageRep(cgImage: untouched).colorAt(x: 0, y: 0)?.alphaComponent, 1)
  }
}

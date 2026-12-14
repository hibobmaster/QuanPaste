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
}

import AppKit
import CoreImage
import XCTest

@testable import Quan

final class RecognitionTests: XCTestCase {
  @MainActor static func sample(_ text: String, height: Int = 160, offset: CGFloat = 55) -> CGImage {
    let c = RenderPipeline.bitmap(1100, height)!
    c.setFillColor(CGColor.white)
    c.fill(CGRect(x: 0, y: 0, width: 1100, height: height))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    text.draw(
      at: CGPoint(x: 35, y: offset),
      withAttributes: [.font: NSFont.systemFont(ofSize: 42), .foregroundColor: NSColor.black])
    NSGraphicsContext.restoreGraphicsState()
    return c.makeImage()!
  }
  func testMixedLocalRecognitionAndTileOverlap() async throws {
    let image = await Self.sample("截图工具 QuanPaste 2026", height: 3300, offset: 240)
    let result = try await RecognitionService.shared.recognize(image)
    XCTAssertTrue(result.text.contains("截图"), result.text)
    XCTAssertTrue(result.text.lowercased().contains("quanpaste"), result.text)
    XCTAssertEqual(result.text.components(separatedBy: "2026").count, 2, result.text)
    XCTAssertTrue(result.items.contains { $0.rect.midY > 235 && $0.rect.midY < 300 })
  }
  func testSmallMixedScriptAndTraditionalChinese() async throws {
    for value in ["繁體中文 測試", "简体中文 测试", "QuanPaste 截图 8355"] {
      let sample = await Self.sample(value)
      let result = try await RecognitionService.shared.recognize(sample, codes: false)
      XCTAssertEqual(result.text.filter { !$0.isWhitespace }, value.filter { !$0.isWhitespace })
      for item in result.items {
        XCTAssertTrue(sample.pixelBounds.contains(item.rect))
        XCTAssertGreaterThan(item.rect.midY, 55)
        XCTAssertLessThan(item.rect.midY, 104)
      }
    }
  }
  func testBarcode() async throws {
    for name in ["CIQRCodeGenerator", "CICode128BarcodeGenerator"] {
      let code = CIFilter(name: name, parameters: ["inputMessage": Data("QP2026".utf8)])!
        .outputImage!
      let enlarged = code.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
      let cg = CIContext().createCGImage(enlarged, from: enlarged.extent)!
      let c = RenderPipeline.bitmap(cg.width + 120, cg.height + 120)!
      c.setFillColor(CGColor.white)
      c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
      c.draw(cg, in: cg.pixelBounds.offsetBy(dx: 60, dy: 60))
      let result = try await RecognitionService.shared.recognize(c.makeImage()!)
      XCTAssertTrue(result.items.contains { $0.kind == .barcode && $0.value == "QP2026" }, name)
      XCTAssertEqual(result.codes, "QP2026")
      let isQR = name == "CIQRCodeGenerator"
      let matches = SensitiveDetector(enabled: [isQR ? .qrCode : .barcode]).masks(
        in: result, region: CGRect(x: 0, y: 0, width: c.width, height: c.height))
      let excluded = SensitiveDetector(enabled: [isQR ? .barcode : .qrCode]).masks(
        in: result, region: CGRect(x: 0, y: 0, width: c.width, height: c.height))
      XCTAssertEqual(matches.count, 1)
      XCTAssertTrue(excluded.isEmpty)
    }
  }
  func testRecognizeThenSeal() async throws {
    let image = await Self.sample("qa@example.test")
    let result = try await RecognitionService.shared.recognize(image, locations: true)
    let marks = SensitiveDetector(enabled: [.email]).masks(in: result, region: image.pixelBounds)
    XCTAssertFalse(marks.isEmpty, "Synthetic OCR output: \(result.text.debugDescription)")
    let doc = ImageDocument(source: image, annotations: marks)
    let output = EditorSession(doc).rendered()!
    let final = try await RecognitionService.shared.recognize(output)
    XCTAssertFalse(final.text.contains("example"), final.text)
  }
  func testMultipleSensitiveLines() async throws {
    let values = [
      "138 0013 8000", "4111 1111 1111 1111", "192.0.2.42",
      "qa@example.test", "password: sample-only", "11010519491231002X",
    ]
    let image = try await MainActor.run {
      let c = try XCTUnwrap(RenderPipeline.bitmap(1100, 160 * values.count))
      for (i, value) in values.enumerated() {
        let line = Self.sample(value)
        c.draw(line, in: line.pixelBounds.offsetBy(dx: 0, dy: CGFloat(i * 160)))
      }
      return try XCTUnwrap(c.makeImage())
    }
    let result = try await RecognitionService.shared.recognize(image, locations: true)
    let masks = SensitiveDetector().masks(in: result, region: image.pixelBounds)
    for i in values.indices {
      XCTAssertTrue(
        masks.contains { Int($0.box.midY) / 160 == i },
        "Missing synthetic line \(i). \(result.text)")
    }
    let render = EditorSession(ImageDocument(source: image, annotations: masks))
    let final = try await RecognitionService.shared.recognize(XCTUnwrap(render.rendered()))
    XCTAssertTrue(final.text.isEmpty, final.text)
  }
  func testCancellation() async {
    let image = await Self.sample("Do not persist")
    let work = Task { try await RecognitionService.shared.recognize(image, background: true) }
    work.cancel()
    do {
      _ = try await work.value
      XCTFail()
    } catch { XCTAssertTrue(error is CancellationError) }
  }
  func testGeometry() {
    let tile = CGRect(x: 120, y: 200, width: 100, height: 500)
    let unit = CGRect(x: 0.1, y: 0.2, width: 0.4, height: 0.1)
    XCTAssertEqual(
      RecognitionService.pixels(unit, tile: tile), CGRect(x: 130, y: 300, width: 40, height: 50))
  }
}

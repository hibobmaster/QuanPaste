import AppKit
import XCTest

@testable import Quan

final class SelectionTests: XCTestCase {
  func testTransformsAndSelection() {
    onMain {
      let img = RenderPipeline.bitmap(600, 400)!.makeImage()!
      let e = Editor(img, img.pixelBounds, false)
      let p = CGPoint(x: 20, y: 20)
      let q = CGPoint(x: 120, y: 20)
      let line = Annotation(tool: .line, points: [p, q])
      let ellipse = Annotation(
        tool: .ellipse, points: [CGPoint(x: 150, y: 80), CGPoint(x: 250, y: 180)])
      e.marks = [line, ellipse]
      XCTAssertTrue(e.selectMark(at: p, extending: false, doubleClick: false))
      XCTAssertTrue(e.selectMark(at: CGPoint(x: 150, y: 130), extending: true, doubleClick: false))
      XCTAssertEqual(e.selectedMarks.count, 2)
      XCTAssertTrue(e.selectMark(at: CGPoint(x: 70, y: 20), extending: false, doubleClick: false))
      e.marks = e.moving!.apply(to: CGPoint(x: 80, y: 40))
      XCTAssertEqual(e.marks[1].first, CGPoint(x: 160, y: 100))
      e.deleteSelection()
      XCTAssertTrue(e.marks.isEmpty)
      e.back(false)
      XCTAssertEqual(e.marks.count, 2)
      let gesture = SelectionGesture(
        kind: .rotate, original: [line], ids: [line.id], rect: line.box, anchor: q, scale: 1)
      let rotated = gesture.apply(to: CGPoint(x: 70, y: 70))[0]
      XCTAssertTrue(rotated.hit(CGPoint(x: 70, y: 50), scale: 1))
      XCTAssertFalse(rotated.hit(p, scale: 1))
      let resize = SelectionGesture(
        kind: .resize, original: [line], ids: [line.id], rect: line.box, anchor: q, scale: 1)
      XCTAssertEqual(resize.apply(to: CGPoint(x: 170, y: 20))[0].box.width, 200)
    }
  }
  func testStyleChangesCoalesce() {
    let image = RenderPipeline.bitmap(8, 8)!.makeImage()!
    let line = Annotation(tool: .line, points: [.zero, CGPoint(x: 5, y: 5)])
    let session = EditorSession(ImageDocument(source: image, annotations: [line]))
    session.selected = [line.id]
    session.applyStyle(AnnotationStyle(width: 5), for: .line, at: 1)
    session.applyStyle(AnnotationStyle(width: 6), for: .line, at: 1.1)
    session.applyStyle(AnnotationStyle(width: 7), for: .line, at: 2)
    session.back(false)
    XCTAssertEqual(session.document.annotations.first?.style.width, 6)
    session.back(false)
    XCTAssertEqual(session.document.annotations.first?.style.width, 3)
  }
}

extension SelectionTests {
  @MainActor func testMaskReviewScrollEdgeResizeAndKeyboardNudgeUndo() throws {
    let image = try XCTUnwrap(RenderPipeline.bitmap(600, 5400)?.makeImage())
    let first = Annotation(
      tool: .redact, points: [CGPoint(x: 50, y: 5010), CGPoint(x: 180, y: 5060)])
    let next = Annotation(
      tool: .redact, points: [CGPoint(x: 420, y: 350), CGPoint(x: 250, y: 290)])
    let doc = ImageDocument(source: image, annotations: [first, next])
    let e = Editor(image, CGRect(x: 0, y: 0, width: 800, height: 600), false, document: doc)
    XCTAssertTrue(e.reviewMask(backwards: false))
    XCTAssertEqual(e.session.selected, [first.id])
    XCTAssertTrue(e.reviewMask(backwards: false))
    XCTAssertTrue(e.canvas!.visiblePixels.contains(next.box))
    XCTAssertEqual(e.resizingHandles(e.handles).count, 8)
    let right = CGPoint(x: e.handles.maxX, y: e.handles.midY)
    XCTAssertTrue(e.selectMark(at: right, extending: false, doubleClick: false))
    let changed = try XCTUnwrap(e.moving).apply(to: CGPoint(x: right.x + 60, y: right.y - 42))
    XCTAssertEqual(changed[1].box.width, next.box.width + 60)
    XCTAssertEqual(changed[1].box.height, next.box.height)
    e.moving = nil
    e.session.nudge(dx: 1, dy: 0, at: 0)
    e.session.nudge(dx: 1, dy: 0, at: 0.1)
    XCTAssertEqual(e.marks[1].box.minX, next.box.minX + 2)
    e.back(false)
    XCTAssertEqual(e.marks[1], next)
    XCTAssertTrue(e.reviewMask(backwards: true))
    XCTAssertEqual(e.session.selected, [next.id])
    e.deleteSelection()
    XCTAssertEqual(e.masksInSelection.map(\.id), [first.id])
    e.back(false)
    XCTAssertEqual(e.masksInSelection.count, 2)
  }
}

extension SelectionTests {
  func testLassoUsesInkAndRotatedGeometry() {
    let line = Annotation(
      tool: .line, points: [CGPoint(x: 10, y: 50), CGPoint(x: 90, y: 50)], angle: .pi / 2)
    let empty = Annotation(tool: .rectangle, points: [.zero, CGPoint(x: 100, y: 100)])
    let outside = Annotation(tool: .redact, points: [CGPoint(x: 61, y: 81), CGPoint(x: 65, y: 86)])
    let lasso = Lasso(
      points: [
        CGPoint(x: 40, y: 60), CGPoint(x: 70, y: 60), CGPoint(x: 70, y: 70), CGPoint(x: 55, y: 70),
        CGPoint(x: 55, y: 90), CGPoint(x: 40, y: 90),
      ], extending: false)
    XCTAssertEqual(lasso.select([line, empty, outside], scale: 1), [line.id])
    var filled = empty
    filled.style.filled = true
    XCTAssertEqual(lasso.select([filled], scale: 1), [filled.id])
    let cut = Annotation(
      tool: .eraser, points: [CGPoint(x: 30, y: 55), CGPoint(x: 80, y: 95)],
      style: AnnotationStyle(region: .rectangle))
    XCTAssertTrue(lasso.select([filled.erased(by: cut, scale: 1)], scale: 1).isEmpty)
  }

  @MainActor func testRotatedRedactionSealsPixelsAndHistory() throws {
    let c = RenderPipeline.bitmap(200, 200)!
    c.setFillColor(NSColor.white.cgColor)
    c.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
    let source = try XCTUnwrap(c.makeImage())
    let mask = Annotation(
      tool: .redact, points: [CGPoint(x: 20, y: 90), CGPoint(x: 180, y: 110)], angle: .pi / 2)
    let text = Annotation(
      tool: .text, points: [CGPoint(x: 95, y: 140)], text: "TEST",
      style: AnnotationStyle(fontSize: 10))
    let session = EditorSession(ImageDocument(source: source, annotations: [text, mask]))
    let snapshot = try XCTUnwrap(session.snapshot(source.pixelBounds, style: FrameStyle()))
    XCTAssertTrue(snapshot.metadata.annotations.isEmpty)
    let pixels = NSBitmapImageRep(cgImage: snapshot.base)
    XCTAssertEqual(pixels.colorAt(x: 100, y: 50)?.redComponent, 0)
    XCTAssertEqual(pixels.colorAt(x: 100, y: 50)?.alphaComponent, 1)
    XCTAssertEqual(pixels.colorAt(x: 50, y: 100)?.redComponent, 1)
    XCTAssertTrue(mask.hit(CGPoint(x: 100, y: 150), scale: 1))
    XCTAssertFalse(mask.hit(CGPoint(x: 50, y: 100), scale: 1))
  }

  func testRotatedFiltersMatchViewport() throws {
    let c = RenderPipeline.bitmap(200, 200)!
    c.setFillColor(NSColor.white.cgColor)
    c.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
    c.setFillColor(NSColor.black.cgColor)
    c.fill(CGRect(x: 100, y: 0, width: 100, height: 200))
    let source = try XCTUnwrap(c.makeImage())
    let area = CGRect(x: 94, y: 140, width: 12, height: 12)
    for tool in [AnnotationTool.blur, .mosaic, .loupe] {
      let mark = Annotation(
        tool: tool, points: [CGPoint(x: 20, y: 90), CGPoint(x: 180, y: 110)], angle: .pi / 2)
      let session = EditorSession(ImageDocument(source: source, annotations: [mark]))
      let full = NSBitmapImageRep(cgImage: try XCTUnwrap(session.rendered()))
      let part = NSBitmapImageRep(cgImage: try XCTUnwrap(session.preview(area)))
      for x in 0..<12 {
        XCTAssertEqual(full.colorAt(x: 94 + x, y: 50), part.colorAt(x: x, y: 2))
      }
      if tool == .blur { XCTAssertGreaterThan(full.colorAt(x: 101, y: 50)!.redComponent, 0.1) }
    }
  }

  func testPaletteExchangeIsAtomic() {
    let name = UUID().uuidString
    let prefs = UserDefaults(suiteName: name)!
    defer { prefs.removePersistentDomain(forName: name) }
    let palette = StylePalette(prefs)
    let code = palette.shareCode
    palette.move(3, 4)
    let changed = palette.favorites
    for bad in [
      "", code + code, code.replacingOccurrences(of: "#FFFFFF", with: "#000000"),
      code.replacingOccurrences(of: "FF", with: "GH"),
    ] {
      XCTAssertFalse(palette.importCode(bad))
      XCTAssertEqual(palette.favorites, changed)
    }
    XCTAssertTrue(palette.importCode(code.lowercased()))
    XCTAssertEqual(palette.favorites, StylePalette.colors)
  }
}

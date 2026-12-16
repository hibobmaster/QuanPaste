import AppKit
import XCTest

@testable import Quan

final class DrawingTests: XCTestCase {
  func testPathsAndText() {
    onMain {
      _ = NSApplication.shared
      let start = CGPoint(x: 32, y: 32)
      let end = CGPoint(x: 120, y: 120)
      let elbow = CGPoint(x: 120, y: 32)
      let polyline = Annotation(tool: .polyline, points: [start, elbow, end])
      XCTAssertTrue(polyline.hit(elbow, scale: 1))
      XCTAssertFalse(polyline.hit(CGPoint(x: 60, y: 60), scale: 1))
      var arrow = Annotation(tool: .arrow, points: [start, elbow])
      XCTAssertFalse(arrow.hit(CGPoint(x: 44, y: 39), scale: 1))
      arrow.style.arrow = .both
      XCTAssertTrue(arrow.hit(CGPoint(x: 44, y: 39), scale: 1))
      let bitmap = RenderPipeline.bitmap(180, 180)!
      let source = bitmap.makeImage()!
      let renderer = RenderPipeline()
      for tool in [AnnotationTool.rounded, .number, .text, .highlighter, .loupe, .polyline] {
        var mark = Annotation(tool: tool, points: [start, end], text: "23")
        mark.style.dash = .dashed
        mark.style.outline = tool == .text ? 2 : 0
        let result = renderer.render(
          ImageDocument(source: source, annotations: [mark]), region: source.pixelBounds)!
        let data = result.dataProvider!.data! as Data
        XCTAssertTrue(data.contains(where: { $0 > 0 }), tool.rawValue)
      }
    }
  }
  func testEraseOnlyTouchesAnnotations() {
    onMain {
      _ = NSApplication.shared
      let img = RenderPipeline.bitmap(250, 250)!.makeImage()!
      let e = Editor(img, img.pixelBounds, false)
      e.selection = img.pixelBounds
      XCTAssertTrue(e.toolbarIndices.contains(-1))
      let p = CGPoint(x: 30, y: 30)
      e.draft = Annotation(tool: .polyline, points: [.zero, p, p])
      e.finishPolyline()
      XCTAssertEqual(e.marks.first?.points.count, 2)
      e.session.checkpoint()
      e.erase(at: p)
      XCTAssertTrue(e.marks.isEmpty)
      XCTAssertTrue(e.image === img)
      e.back(false)
      XCTAssertEqual(e.marks.count, 1)
    }
  }
}

extension DrawingTests {
  func testRegionEraserPreservesSourceAndMasks() throws {
    let source = try XCTUnwrap(RenderPipeline.bitmap(100, 100)?.makeImage())
    let mark = Annotation(
      tool: .rectangle, points: [.zero, CGPoint(x: 100, y: 100)],
      style: AnnotationStyle(filled: true))
    let mask = Annotation(tool: .redact, points: [CGPoint(x: 45, y: 45), CGPoint(x: 55, y: 55)])
    let session = EditorSession(ImageDocument(source: source, annotations: [mark, mask]))
    let hole = Annotation(
      tool: .eraser, points: [CGPoint(x: 80, y: 80), CGPoint(x: 20, y: 10)],
      style: AnnotationStyle(region: .circle))
    XCTAssertEqual(hole.box, CGRect(x: 20, y: 20, width: 60, height: 60))
    session.draft = hole
    let preview = try XCTUnwrap(session.rendered())
    session.commit()
    func pixel(_ image: CGImage, _ x: Int) -> NSColor {
      NSBitmapImageRep(cgImage: image).colorAt(x: x, y: 50)!
    }
    let image = try XCTUnwrap(session.rendered())
    XCTAssertEqual(pixel(preview, 30).alphaComponent, 0)
    XCTAssertEqual(pixel(image, 30).alphaComponent, 0)
    XCTAssertEqual(pixel(image, 50).alphaComponent, 1)
    XCTAssertEqual(pixel(image, 50).redComponent, 0)
    XCTAssertEqual(pixel(image, 10).redComponent, 1)
    XCTAssertEqual(pixel(source, 10).alphaComponent, 0)
    let copy = try JSONDecoder().decode(
      Annotation.self, from: JSONEncoder().encode(session.document.annotations[0]))
    XCTAssertFalse(copy.hit(CGPoint(x: 30, y: 50), scale: 1))
    XCTAssertTrue(copy.hit(CGPoint(x: 25, y: 25), scale: 1))
    session.selected = [mark.id]
    session.nudge(dx: 20, dy: 0)
    XCTAssertTrue(session.document.annotations[0].hit(CGPoint(x: 30, y: 50), scale: 1))
    session.back(false)
    session.back(false)
    XCTAssertEqual(session.document.annotations, [mark, mask])
  }

  func testShapesAndArrowHeads() {
    for tool in [AnnotationTool.highlighter, .mosaic, .blur, .eraser] {
      let mark = Annotation(
        tool: tool, points: [.zero, CGPoint(x: 140, y: 100)],
        style: AnnotationStyle(region: .ellipse))
      XCTAssertFalse(mark.stroke)
      XCTAssertTrue(mark.path(1).contains(mark.box.center))
      XCTAssertFalse(mark.path(1).contains(CGPoint(x: 5, y: 5)))
    }
    var paths = Set<Data>()
    for shape in ArrowHead.allCases {
      let mark = Annotation(
        tool: .arrow, points: [CGPoint(x: 10, y: 50), CGPoint(x: 90, y: 50)],
        style: AnnotationStyle(arrow: .both, head: shape))
      let c = RenderPipeline.bitmap(100, 100)!
      mark.paint(c, 1, filters: CIContext())
      paths.insert(c.makeImage()!.dataProvider!.data! as Data)
      XCTAssertTrue(mark.hit(CGPoint(x: 12, y: 50), scale: 1))
    }
    XCTAssertEqual(paths.count, ArrowHead.allCases.count)
  }

  @MainActor func testPerToolTipsAndLegacyDefaults() throws {
    let name = UUID().uuidString
    let prefs = UserDefaults(suiteName: name)!
    defer { prefs.removePersistentDomain(forName: name) }
    let palette = StylePalette(prefs)
    let image = try XCTUnwrap(RenderPipeline.bitmap(900, 200)?.makeImage())
    let e = Editor(image, image.pixelBounds, false, document: ImageDocument(source: image))
    e.palette = palette
    e.tool = .brush
    var tips = palette.tips(.brush)
    XCTAssertEqual(tips.widths, [3])
    tips.resize(8)
    XCTAssertEqual(tips.widths.count, 5)
    palette.saveTips(tips, for: .brush)
    e.chooseTip(4, delta: 1)
    XCTAssertEqual(palette.tips(.brush).active, 4)
    XCTAssertEqual(palette.load(.brush).width, tips.widths[4] + 1)
    e.updateStyle { $0.width = 8 }
    e.chooseTip(0)
    XCTAssertEqual(palette.tips(.brush).widths[4], 8)
    XCTAssertEqual(palette.load(.brush).width, 3)
    XCTAssertEqual(palette.tips(.highlighter).widths, [16])
    tips.resize(0)
    XCTAssertEqual(tips.widths, [3])
  }
}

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

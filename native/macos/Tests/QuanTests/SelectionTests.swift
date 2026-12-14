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

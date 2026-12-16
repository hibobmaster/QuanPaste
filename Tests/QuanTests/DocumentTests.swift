import XCTest

@testable import Quan

final class DocumentTests: XCTestCase {
  func testDocumentConversionAndTransaction() throws {
    let source = try XCTUnwrap(RenderPipeline.bitmap(32, 64)?.makeImage())
    let doc = ImageDocument(source: source, scale: 2)
    let r = CGRect(x: 4, y: 20, width: 16, height: 8)
    XCTAssertEqual(doc.topLeft(r).origin.y, 36)
    XCTAssertEqual(
      doc.screenPoint(r.origin, in: CGRect(x: -100, y: -80, width: 16, height: 32)),
      CGPoint(x: -98, y: -70))
    let session = EditorSession(doc)
    session.draft = Annotation(tool: .redact, points: [r.origin, CGPoint(x: r.maxX, y: r.maxY)])
    session.commit()
    let marks = session.document.annotations
    XCTAssertEqual(
      try JSONDecoder().decode([Annotation].self, from: JSONEncoder().encode(marks)), marks)
    session.back(false)
    XCTAssertTrue(session.document.annotations.isEmpty)
    session.back(true)
    XCTAssertEqual(marks, session.document.annotations)
    XCTAssertNil(session.crop(.zero))
  }
}

import AppKit
import XCTest

@testable import Quan

final class EditableHistoryTests: XCTestCase {
  @MainActor func testOnlyCroppedSanitizedPixelsAndSafeAnnotationsPersist() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(root)
    let ctx = RenderPipeline.bitmap(640, 400)!
    ctx.setFillColor(CGColor.white)
    ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 400))
    let source = ctx.makeImage()!
    let text = Annotation(tool: .text, points: [CGPoint(x: 90, y: 90)], text: "PRIVATE")
    let mask = Annotation(tool: .redact, points: [CGPoint(x: 80, y: 80), CGPoint(x: 300, y: 160)])
    let arrow = Annotation(
      tool: .arrow, points: [CGPoint(x: 200, y: 220), CGPoint(x: 280, y: 230)])
    let session = EditorSession(ImageDocument(source: source, annotations: [text, arrow, mask]))
    let r = CGRect(x: 60, y: 60, width: 320, height: 260)
    let snapshot = try XCTUnwrap(session.snapshot(r, style: .plain))
    let final = try XCTUnwrap(session.crop(r))
    let id = UUID().uuidString.lowercased()
    try await store.add(final, limit: 10, id: id, snapshot: snapshot)
    let result = try await store.editable(id)
    let saved = try XCTUnwrap(result)
    XCTAssertEqual(saved.document.full.size, r.size)
    XCTAssertEqual(saved.metadata.annotations.count, 1)
    XCTAssertEqual(saved.metadata.annotations[0].first, CGPoint(x: 140, y: 160))
    XCTAssertEqual(NSBitmapImageRep(cgImage: saved.base).colorAt(x: 60, y: 210)?.redComponent, 0)
    let files = try await store.documentFiles(id)
    let json = try String(contentsOf: files[1], encoding: .utf8)
    XCTAssertFalse(json.contains("PRIVATE"))
    let reload = EditorSession(saved.document)
    XCTAssertTrue(reload.undo.isEmpty)
    let output = reload.rendered()!
    XCTAssertEqual(output.dataProvider?.data as Data?, final.dataProvider?.data as Data?)
    try await store.trim(0)
    XCTAssertTrue(files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
  }
  func testUnavailableDocumentFallback() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let image = RenderPipeline.bitmap(80, 50)!.makeImage()!
    let store = Store(root)
    let id = UUID().uuidString.lowercased()
    try await store.add(image, limit: 10, id: id)
    let noDocument = try await store.editable(id)
    XCTAssertNil(noDocument)
    let oldImage = try await store.load(id)
    XCTAssertEqual(oldImage.width, 80)
    let new = try await store.replace(
      id, with: image,
      snapshot: EditorSession(ImageDocument(source: image)).snapshot(
        image.pixelBounds, style: .plain))
    let fresh = try XCTUnwrap(new)
    let paths = try await store.documentFiles(fresh)
    try Data("broken".utf8).write(to: paths[1])
    let missing = try await store.editable(fresh)
    XCTAssertNil(missing)
    let readable = try await store.load(fresh)
    XCTAssertEqual(readable.width, 80)
  }
}

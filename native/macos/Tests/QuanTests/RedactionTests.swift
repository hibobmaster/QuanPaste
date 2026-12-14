import AppKit
import XCTest

@testable import Quan

final class RedactionTests: XCTestCase {
  func testPatternsAndOptOut() {
    let cases: [(SensitiveCategory, String, String)] = [
      (.email, "qa@example.test", "qa@example"),
      (.phone, "+86 138 0013 8000", "123456"),
      (.identity, "11010519491231002X", "110105194912310025"),
      (.card, "4111 1111 1111 1111", "4111 1111 1111 1112"),
      (.ip, "192.0.2.1", "256.0.2.1"),
      (.ip, "2001:db8::1", "12:24:00"),
      (.secret, "password: example-only", "version: 1.0"),
    ]
    for (kind, yes, no) in cases {
      let detector = SensitiveDetector(enabled: [kind])
      XCTAssertEqual(detector.matches(yes).count, 1, kind.rawValue)
      XCTAssertTrue(detector.matches(no).isEmpty, kind.rawValue)
      XCTAssertTrue(SensitiveDetector(enabled: []).matches(yes).isEmpty)
    }
    XCTAssertFalse(SensitiveDetector.validID("11010519990230002X"))
  }
  func testMaskAlwaysOpaqueAndLast() throws {
    let c = RenderPipeline.bitmap(160, 160)!
    c.setFillColor(CGColor.white)
    c.fill(CGRect(x: 0, y: 0, width: 160, height: 160))
    let p = CGPoint(x: 30, y: 30)
    let q = CGPoint(x: 100, y: 100)
    let mask = Annotation(tool: .redact, points: [p, q], style: AnnotationStyle(opacity: 0.01))
    let overlay = Annotation(
      tool: .rectangle, points: [p, q], style: AnnotationStyle(filled: true))
    let session = EditorSession(
      ImageDocument(source: c.makeImage()!, annotations: [mask, overlay]))
    let result = NSBitmapImageRep(cgImage: session.rendered()!)
    let pixel = try XCTUnwrap(result.colorAt(x: 75, y: 85))
    XCTAssertEqual(pixel.alphaComponent, 1)
    XCTAssertEqual(pixel.redComponent, 0)
  }
  func testTranslatedBarcodeAndText() {
    let box = CGRect(x: 10, y: 15, width: 80, height: 18)
    let code = CGRect(x: 110, y: 15, width: 40, height: 40)
    let region = CGRect(x: 230, y: 380, width: 180, height: 60)
    let result = RecognitionResult(items: [
      RecognizedItem(kind: .text, value: "qa@example.test", rect: box),
      RecognizedItem(kind: .barcode, value: "", rect: code),
    ])
    let marks = SensitiveDetector(enabled: [.email, .code]).masks(in: result, region: region)
    XCTAssertEqual(marks.count, 2)
    XCTAssertTrue(marks[0].box.contains(box.offsetBy(dx: 230, dy: 380)))
    XCTAssertTrue(region.contains(marks[1].box))
  }
  func testSourceAndThumbnailReplaced() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = Store(url)
    let c = RenderPipeline.bitmap(320, 240)!
    c.setFillColor(CGColor.white)
    c.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
    let old = UUID().uuidString.lowercased()
    try await store.add(c.makeImage()!, limit: 10, id: old)
    c.setFillColor(CGColor.black)
    c.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
    let id = try await store.replace(old, with: c.makeImage()!)
    let fresh = try XCTUnwrap(id)
    let ids = try await store.ids()
    XCTAssertEqual(ids, [fresh])
    for thumb in [true, false] {
      let original = try await store.file(old, thumb)
      XCTAssertFalse(FileManager.default.fileExists(atPath: original.path))
      let result = try await store.load(fresh, thumb)
      let pixel = NSBitmapImageRep(cgImage: result).colorAt(x: 80, y: 80)!
      XCTAssertLessThan(pixel.redComponent, 0.05)
    }
  }
}

extension RedactionTests {
  @MainActor func testCancelAndReplaceLinkedPinsWithQueuedRecoveryWrites() async throws {
    _ = NSApplication.shared
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = Store(root)
    let archive = PinArchive(directory: root.appendingPathComponent("pins"))
    let manager = app.pinManager
    XCTAssertNil(manager.archive)
    manager.enableRestoration(true, archive: archive)
    let c = try XCTUnwrap(RenderPipeline.bitmap(200, 100))
    c.setFillColor(CGColor.white)
    c.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
    let source = try XCTUnwrap(c.makeImage())
    let id = UUID().uuidString.lowercased()
    try await store.add(source, limit: 2, id: id)
    try await store.index(id, text: "old synthetic marker")
    let display = NSImage(cgImage: source, size: .zero)
    let pins = [app.pin(display), app.pin(display), app.pin(display)]
    defer {
      pins.forEach { $0.closePin() }
      manager.enableRestoration(false, archive: archive)
      try? FileManager.default.removeItem(at: root)
    }
    for pin in pins.prefix(2) {
      pin.sourceID = id
      pin.transform.effect = .invert
    }
    manager.saveSession()
    let document = ImageDocument(source: source)
    let e = Editor(source, CGRect(x: 0, y: 0, width: 800, height: 600), false, document: document)
    e.sourcePin = pins[0]
    e.sourceID = id
    e.draft = Annotation(tool: .redact, points: [.zero, CGPoint(x: 200, y: 100)])
    e.commit()
    var asked = false
    actionPasteboard.clearContents()
    let before = actionPasteboard.changeCount
    e.finish(.copy) { _, _, _ in
      asked = true
      return false
    }
    XCTAssertTrue(asked)
    XCTAssertEqual(actionPasteboard.changeCount, before)
    XCTAssertFalse(app.busy)
    XCTAssertTrue(e.masked)
    let image = try XCTUnwrap(e.crop())
    let next = try await e.replaceSources(
      with: image, display: NSImage(cgImage: image, size: .zero),
      snapshot: e.session.snapshot(e.full, style: .plain), limit: 2, store: store)
    let revision = try XCTUnwrap(next)
    XCTAssertNotEqual(revision, id)
    e.back(false)
    XCTAssertFalse(e.masked)
    XCTAssertTrue(e.session.undo.isEmpty && e.session.redo.isEmpty)
    XCTAssertEqual(NSBitmapImageRep(cgImage: e.rendered()!).colorAt(x: 23, y: 27)?.redComponent, 0)
    manager.disk.sync {}
    let restored = try archive.load()
    XCTAssertEqual(restored.count, 3)
    for (state, pixels) in restored {
      let affected = state.id != pins[2].id
      XCTAssertEqual(state.sourceID, affected ? revision : nil)
      XCTAssertEqual(state.style.effect, .normal)
      let pixel = NSBitmapImageRep(cgImage: pixels).colorAt(x: 24, y: 43)
      XCTAssertEqual(pixel?.redComponent, affected ? 0 : 1)
    }
    let hits = try await store.search("synthetic")
    XCTAssertTrue(hits.isEmpty)
  }
}

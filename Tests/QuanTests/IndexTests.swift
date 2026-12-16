import AppKit
import XCTest

@testable import Quan

final class IndexTests: XCTestCase {
  func testDisabledSearchCleansOrphanTextOnlyOnce() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let db = try HistoryDatabase(root)
    guard db.trigram else { return }
    // Simulate an inconsistent index with no matching OCR record.
    try db.exec("INSERT INTO text_search(body) VALUES('orphan sample 8355')")
    try await Store(root).clearIndex()
    XCTAssertTrue(try db.rows("SELECT body FROM text_search").isEmpty)
    XCTAssertTrue(
      try db.rows("SELECT rowid FROM text_search WHERE text_search MATCH '8355'").isEmpty)
    let bytes = try Data(contentsOf: root.appendingPathComponent("history.db"))
    XCTAssertNil(bytes.range(of: Data("orphan sample 8355".utf8)))
    if !db.compactAfterRemoval {
      let version = try db.rows("PRAGMA data_version")
      try await Store(root).clearIndex()
      XCTAssertEqual(try db.rows("PRAGMA data_version"), version)
    }
  }

  func testReopeningCurrentIndexDoesNotWriteAndRestoresDisabledProtection() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let db = try HistoryDatabase(root)
    let id = UUID().uuidString.lowercased()
    try db.rows("INSERT INTO shots VALUES(?)", [id])
    try db.rows("INSERT INTO ocr VALUES(?, ?, 0)", [id, "synthetic 8355"])
    // Observe commits by other connections without depending on filesystem timestamps.
    let version = try db.rows("PRAGMA data_version")
    let reopened = try HistoryDatabase(root)
    XCTAssertEqual(reopened.trigram, db.trigram)
    XCTAssertEqual(try reopened.rows("SELECT body FROM ocr"), [["synthetic 8355"]])
    guard db.trigram, !db.compactAfterRemoval else { return }
    XCTAssertEqual(try db.rows("PRAGMA data_version"), version)
    let option = "SELECT v FROM text_search_config WHERE k='secure-delete'"
    XCTAssertEqual(try db.rows(option), [["1"]])
    try db.exec("INSERT INTO text_search(text_search,rank) VALUES('secure-delete',0)")
    XCTAssertNotEqual(try db.rows(option), [["1"]])
    let repaired = try HistoryDatabase(root)
    XCTAssertTrue(repaired.trigram)
    XCTAssertFalse(repaired.compactAfterRemoval)
    XCTAssertEqual(try repaired.rows(option), [["1"]])
    XCTAssertEqual(
      try repaired.rows("SELECT body FROM text_search WHERE text_search MATCH '8355'"),
      [["synthetic 8355"]])
  }

  func testDebounceHidesOldResultsUntilCurrentSearchCompletes() {
    let waiting = HistorySearch(revision: 1, input: "截图", settled: "截")
    XCTAssertFalse(waiting.ready)
    XCTAssertFalse(waiting.current("截"))
    let running = HistorySearch(revision: 1, input: "截图", settled: "截图")
    XCTAssertTrue(running.ready)
    XCTAssertFalse(running.current("截"))
    XCTAssertFalse(running.current(nil))
    XCTAssertTrue(running.current("截图"))
    XCTAssertNotEqual(running, HistorySearch(revision: 2, input: "截图", settled: "截图"))
    XCTAssertEqual(HistorySearch.normalize(" ＱｕａｎＰａｓｔｅ \n"), "QuanPaste")
  }
  @MainActor func testMaskedHistoryHasNoOldOCRorUndoData() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(root)
    let frame = RenderPipeline.bitmap(560, 110)!
    frame.setFillColor(CGColor.white)
    frame.fill(CGRect(x: 0, y: 0, width: 560, height: 110))
    let label = Annotation(
      tool: .text, points: [CGPoint(x: 22, y: 22)], text: "qa@example.test",
      style: AnnotationStyle(rgb: 0, fontSize: 38))
    let session = EditorSession(ImageDocument(source: frame.makeImage()!, annotations: [label]))
    let rect = session.document.full
    let id = UUID().uuidString.lowercased()
    try await store.add(
      session.rendered()!, limit: 3, id: id, snapshot: session.snapshot(rect, style: .plain))
    try await store.index(id, text: label.text)
    let oldFiles = try await store.documentFiles(id)
    let detected = try await RecognitionService.shared.recognize(
      session.rendered()!, locations: true)
    let masks = SensitiveDetector(enabled: [.email]).masks(in: detected, region: rect)
    XCTAssertFalse(masks.isEmpty)
    session.document.annotations += masks
    let fresh = try await store.replace(
      id, with: session.rendered()!, snapshot: session.snapshot(rect, style: .plain))
    let newID = try XCTUnwrap(fresh)
    let base = try await store.editable(newID)
    XCTAssertTrue(try XCTUnwrap(base).metadata.annotations.isEmpty)
    XCTAssertTrue(oldFiles.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    let index = HistoryIndex(store: store)
    index.configure(enabled: true)
    while let task = index.task { await task.value }
    let hits = try await store.search("example")
    XCTAssertTrue(hits.isEmpty)
    let db = try HistoryDatabase(root)
    XCTAssertTrue(try db.rows("SELECT id FROM ocr WHERE id=?", [id]).isEmpty)
    if db.trigram {
      XCTAssertTrue(
        try db.rows("SELECT rowid FROM text_search WHERE text_search MATCH ?", ["example"]).isEmpty)
    }
  }
  func testFullTextLiteralAndDeletion() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(root)
    let img = RenderPipeline.bitmap(80, 40)!.makeImage()!
    let id = UUID().uuidString.lowercased()
    try await store.add(img, limit: 4, id: id)
    let index = try await store.pendingIndex()
    XCTAssertEqual(index.1, [id])
    try await store.index(id, text: "屏幕截图测试 QuanPaste Version 0217 \"quote\" * OR\nhello!")
    for query in ["幕", "截图", "屏幕截图", "uanP", " ＱｕａｎＰａｓｔｅ ", "0217", "\"quote\"", "* OR", "hello!"] {
      let result = try await store.search(query)
      let fallback = try await store.search(query, forceScan: true)
      XCTAssertEqual(result.first?.id, id, query)
      XCTAssertEqual(result, fallback)
      XCTAssertNotNil(result.first?.snippet)
    }
    let replacement = try await store.replace(id, with: img)
    let newID = try XCTUnwrap(replacement)
    let late = try await store.index(id, text: "Old private value")
    XCTAssertFalse(late)
    let old = try await store.search("QuanPaste")
    XCTAssertTrue(old.isEmpty)
    try await store.index(newID, text: nil)
    let status = try await store.pendingIndex()
    XCTAssertEqual(status.0.failed, 1)
    try await store.clearIndex(failuresOnly: true)
    let pending = try await store.pendingIndex()
    XCTAssertEqual(pending.1, [newID])
    try await store.index(newID, text: "Second")
    try await store.trim(0)
    let deleted = try await store.search("Second")
    XCTAssertTrue(deleted.isEmpty)
    let db = try HistoryDatabase(root)
    XCTAssertEqual(try db.rows("SELECT count(*) FROM ocr"), [["0"]])
    if db.trigram { XCTAssertEqual(try db.rows("SELECT count(*) FROM text_search"), [["0"]]) }
  }
  @MainActor func testBackgroundBackfillRebuildAndDisable() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(root)
    let c = RenderPipeline.bitmap(640, 120)!
    c.setFillColor(CGColor.white)
    c.fill(CGRect(x: 0, y: 0, width: 640, height: 120))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    "Offline 8355".draw(
      at: CGPoint(x: 40, y: 35),
      withAttributes: [.font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.black])
    NSGraphicsContext.restoreGraphicsState()
    try await store.add(c.makeImage()!, limit: 10)
    let index = HistoryIndex(store: store)
    for rebuild in [false, true] {
      index.configure(enabled: true, rebuild: rebuild)
      while let task = index.task { await task.value }
      let found = try await store.search("8355")
      XCTAssertEqual(found.count, 1)
      XCTAssertEqual(index.progress.done, 1)
      XCTAssertNil(index.error)
    }
    index.configure(enabled: false)
    await index.task?.value
    let empty = try await store.search("8355")
    XCTAssertTrue(empty.isEmpty)
    let ids = try await store.ids()
    XCTAssertEqual(ids.count, 1)
  }
}

extension IndexTests {
  func testReplacementPurgesTokenPostingsAndDoesNotDeleteOtherResults() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(root)
    let img = try XCTUnwrap(RenderPipeline.bitmap(40, 20)?.makeImage())
    let id = UUID().uuidString.lowercased()
    let kept = UUID().uuidString.lowercased()
    let token = "synthetic-test-only-秘密测试样本"
    for (key, text) in [(id, token), (kept, "保留这条结果")] {
      try await store.add(img, limit: 3, id: key)
      try await store.index(key, text: text)
    }
    let reader = try HistoryDatabase(root)
    if reader.trigram {
      try reader.exec("CREATE VIRTUAL TABLE terms USING fts5vocab(text_search, 'row')")
      XCTAssertEqual(try reader.rows("SELECT term FROM terms WHERE term='测试样'"), [["测试样"]])
    }
    let fresh = try await store.replace(id, with: img)
    XCTAssertNotNil(fresh)
    if reader.trigram {
      XCTAssertTrue(try reader.rows("SELECT term FROM terms WHERE term='测试样'").isEmpty)
    }
    let found = try await store.search("保留这")
    XCTAssertEqual(found.map(\.id), [kept])
    let bytes = try Data(contentsOf: root.appendingPathComponent("history.db"))
    XCTAssertNil(bytes.range(of: Data(token.utf8)))
    let previous = try await store.search("测试样本", forceScan: true)
    XCTAssertTrue(previous.isEmpty)
  }
}

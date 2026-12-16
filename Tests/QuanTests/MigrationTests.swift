import AppKit
import SQLite3
import XCTest

@testable import Quan

final class MigrationTests: XCTestCase {
  func testXML() throws {
    let key = UUID().uuidString
    let prefs = UserDefaults(suiteName: key)!
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(key)
    defer {
      prefs.removePersistentDomain(forName: key)
      try? FileManager.default.removeItem(at: file)
    }
    let xml = """
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE properties SYSTEM "http://java.sun.com/dtd/properties.dtd">
      <properties><entry key="keys">A,S,H,C,R</entry><entry key="format">WEBP</entry><entry key="history">false</entry><entry key="quality">-1</entry></properties>
      """
    try Data(xml.utf8).write(to: file)
    prefs.set(["F1", "F3", "H", "C", "R"], forKey: "keys")
    Legacy().migrate(file, prefs)
    XCTAssertEqual(prefs.string(forKey: "format"), "WEBP")
    XCTAssertEqual(prefs.stringArray(forKey: "keys")?.first, "F1")
    XCTAssertEqual(prefs.object(forKey: "history") as? Bool, false)
    XCTAssertNil(prefs.object(forKey: "quality"))
    prefs.set("JPEG", forKey: "format")
    Legacy().migrate(file, prefs)
    XCTAssertEqual(prefs.string(forKey: "format"), "JPEG")
  }
  func testHistory() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    var db: OpaquePointer?
    let id = UUID().uuidString.lowercased()
    XCTAssertEqual(sqlite3_open(root.appendingPathComponent("history.db").path, &db), 0)
    XCTAssertEqual(
      sqlite3_exec(
        db, "CREATE TABLE shots(id TEXT UNIQUE); INSERT INTO shots VALUES('\(id)')", nil, nil, nil),
      0)
    sqlite3_close(db)
    let store = Store(root)
    let img = CGContext(
      data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 40,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      .makeImage()!
    try await store.add(img, limit: 0)
    let old = try await store.ids()
    XCTAssertEqual(old, [id])
    try await store.add(img, limit: 1)
    let rows = try await store.ids()
    XCTAssertEqual(rows.count, 1)
    XCTAssertNotEqual(rows.first, id)
    let preview = try await store.load(rows[0], true)
    XCTAssertEqual(preview.width, 10)
    try await store.trim(0)
    for d in ["images", "thumbnails"] {
      XCTAssertTrue(try fm.contentsOfDirectory(atPath: root.appendingPathComponent(d).path).isEmpty)
    }
  }
}

extension MigrationTests {
  func testRollbackStillAllowsReadingLegacyImagesAndRetriesMigration() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(
      at: root.appendingPathComponent("images"), withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let id = UUID().uuidString.lowercased()
    var db: OpaquePointer?
    XCTAssertEqual(sqlite3_open(root.appendingPathComponent("history.db").path, &db), SQLITE_OK)
    defer { sqlite3_close(db) }
    // Simulate an interrupted/incompatible previous attempt at adding an index.
    let setup =
      "CREATE TABLE shots(id TEXT UNIQUE); INSERT INTO shots VALUES('\(id)'); CREATE TABLE ocr(incomplete INTEGER);"
    XCTAssertEqual(sqlite3_exec(db, setup, nil, nil, nil), SQLITE_OK)
    let store = Store(root)
    let file = try await store.file(id, false)
    let img = try XCTUnwrap(RenderPipeline.bitmap(81, 53)?.makeImage())
    try Codec.encode(img, Export(format: "PNG")).write(to: file)
    let original = try Data(contentsOf: file)
    do {
      _ = try await store.pendingIndex()
      XCTFail("An incompatible schema must not silently accept writes")
    } catch {}
    let rows = try await store.entries()
    XCTAssertEqual(rows.map(\.id), [id])
    let snapshot = try await store.editable(id)
    XCTAssertNil(snapshot)
    let read = try await store.load(id)
    XCTAssertEqual(read.width, 81)
    let reader = try HistoryDatabase(root, readOnly: true)
    XCTAssertEqual(try reader.rows("SELECT name FROM sqlite_master WHERE name='documents'"), [])
    XCTAssertEqual(sqlite3_exec(db, "DROP TABLE ocr", nil, nil, nil), SQLITE_OK)
    let pending = try await store.pendingIndex()
    XCTAssertEqual(pending.1, [id])
    XCTAssertEqual(try Data(contentsOf: file), original)
    try await store.index(id, text: "Example 回滚测试")
    let hits = try await store.search("回滚")
    XCTAssertEqual(hits.map(\.id), [id])
  }

  func testDatabaseErrorPreservesSQLiteContext() throws {
    let fm = FileManager.default
    let missingRoot = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    XCTAssertThrowsError(try HistoryDatabase(missingRoot, readOnly: true)) { error in
      guard let dbError = error as? DatabaseError else {
        XCTFail("Expected DatabaseError, got \(error)")
        return
      }
      XCTAssertEqual(dbError.operation, "open")
      XCTAssertEqual(dbError.code, SQLITE_CANTOPEN)
      XCTAssertFalse(dbError.message.isEmpty)
      XCTAssertTrue(dbError.localizedDescription.contains(String(SQLITE_CANTOPEN)))
      XCTAssertTrue(dbError.localizedDescription.contains(dbError.message))
    }

    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let db = try HistoryDatabase(root)

    XCTAssertThrowsError(try db.exec("SELECT * FROM missing_table_xyz")) { error in
      guard let dbError = error as? DatabaseError else {
        XCTFail("Expected DatabaseError, got \(error)")
        return
      }
      XCTAssertEqual(dbError.operation, "exec")
      XCTAssertEqual(dbError.code, SQLITE_ERROR)
      XCTAssertFalse(dbError.message.isEmpty)
    }

    XCTAssertThrowsError(try db.rows("SELECT * FROM missing_table_xyz")) { error in
      guard let dbError = error as? DatabaseError else {
        XCTFail("Expected DatabaseError, got \(error)")
        return
      }
      XCTAssertEqual(dbError.operation, "prepare")
      XCTAssertEqual(dbError.code, SQLITE_ERROR)
      XCTAssertFalse(dbError.message.isEmpty)
    }

    let id = UUID().uuidString.lowercased()
    try db.rows("INSERT INTO shots VALUES(?)", [id])
    XCTAssertThrowsError(try db.rows("INSERT INTO shots VALUES(?)", [id])) { error in
      guard let dbError = error as? DatabaseError else {
        XCTFail("Expected DatabaseError, got \(error)")
        return
      }
      XCTAssertEqual(dbError.operation, "step")
      XCTAssertEqual(dbError.code, SQLITE_CONSTRAINT)
      XCTAssertEqual(dbError.extendedCode, SQLITE_CONSTRAINT | (8 << 8))
      XCTAssertFalse(dbError.message.isEmpty)
    }
  }
}

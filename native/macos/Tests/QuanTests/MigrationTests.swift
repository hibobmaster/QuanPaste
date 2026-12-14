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

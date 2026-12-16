package import Foundation
import SQLite3

/// Owned exclusively by Store. Keep the legacy shots table readable by 0.3.
package final class HistoryDatabase {
  var trigram = false
  var compactAfterRemoval = false
  func purgeRemovedTerms() throws {
    if compactAfterRemoval { try exec("INSERT INTO text_search(text_search) VALUES('optimize')") }
  }
  func searchRows(_ query: String, _ value: String) throws -> [[String]] {
    sqlite3_progress_handler(handle, 1000, { _ in Task.isCancelled ? 1 : 0 }, nil)
    defer { sqlite3_progress_handler(handle, 0, nil, nil) }
    try Task.checkCancellation()
    return try rows(query, [value])
  }
  private var handle: OpaquePointer?
  package init(_ root: URL, readOnly: Bool = false) throws {
    if !readOnly {
      try FileManager.default.createDirectory(
        at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
    guard
      sqlite3_open_v2(root.appendingPathComponent("history.db").path, &handle, flags, nil)
        == SQLITE_OK
    else {
      sqlite3_close(handle)
      handle = nil
      throw CocoaError(.fileReadUnknown)
    }
    sqlite3_busy_timeout(handle, 2000)
    if readOnly { return }
    try exec("PRAGMA foreign_keys=ON; PRAGMA secure_delete=ON;")
    try transaction {
      try exec(
        """
        CREATE TABLE IF NOT EXISTS shots(id TEXT UNIQUE);
        CREATE TABLE IF NOT EXISTS documents(
          id TEXT PRIMARY KEY REFERENCES shots(id) ON DELETE CASCADE,
          format INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS cleanup(id TEXT PRIMARY KEY);
        """)
      try migrateSearch()
    }
  }
  deinit { sqlite3_close(handle) }
  func exec(_ sql: String) throws {
    guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else {
      throw CocoaError(.fileWriteUnknown)
    }
  }
  func transaction(_ block: () throws -> Void) throws {
    try exec("BEGIN IMMEDIATE")
    do {
      try block()
      try exec("COMMIT")
    } catch {
      try? exec("ROLLBACK")
      throw error
    }
  }
  @discardableResult package func rows(_ query: String, _ args: [String] = []) throws -> [[String]] {
    var statement: OpaquePointer?
    defer { sqlite3_finalize(statement) }
    guard sqlite3_prepare_v2(handle, query, -1, &statement, nil) == SQLITE_OK else {
      throw CocoaError(.fileReadCorruptFile)
    }
    for (index, value) in args.enumerated() {
      guard
        sqlite3_bind_text(
          statement, Int32(index + 1), value, -1,
          unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK
      else { throw CocoaError(.fileWriteUnknown) }
    }
    var values = [[String]]()
    while true {
      switch sqlite3_step(statement) {
      case SQLITE_ROW:
        values.append(
          (0..<sqlite3_column_count(statement)).map { column in
            sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
          })
      case SQLITE_DONE: return values
      case SQLITE_INTERRUPT: throw CancellationError()
      default: throw CocoaError(.fileWriteUnknown)
      }
    }
  }
}

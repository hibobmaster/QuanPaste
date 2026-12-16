package import Foundation
import OSLog
import SQLite3

package struct DatabaseError: Error, LocalizedError, CustomDebugStringConvertible, Equatable, Sendable {
  package let operation: String
  package let code: Int32
  package let extendedCode: Int32
  package let message: String

  package var errorDescription: String? {
    if extendedCode != code {
      return "SQLite \(operation) failed (\(code)/\(extendedCode)): \(message)"
    }
    return "SQLite \(operation) failed (\(code)): \(message)"
  }

  package var debugDescription: String {
    errorDescription ?? "SQLite \(operation) failed (\(code)): \(message)"
  }

  static func capture(
    _ handle: OpaquePointer?, code: Int32, operation: String
  ) -> DatabaseError {
    let primary = handle.map { sqlite3_errcode($0) } ?? code
    let resolvedCode = primary != SQLITE_OK ? primary : code
    let extended = handle.map { sqlite3_extended_errcode($0) } ?? resolvedCode
    let rawMessage =
      handle.flatMap { sqlite3_errmsg($0).map { String(cString: $0) } }
      ?? sqlite3_errstr(resolvedCode).map { String(cString: $0) }
      ?? "unknown error"
    return DatabaseError(
      operation: operation,
      code: resolvedCode,
      extendedCode: extended,
      message: rawMessage
    )
  }
}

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
    let openRC = sqlite3_open_v2(
      root.appendingPathComponent("history.db").path, &handle, flags, nil)
    guard openRC == SQLITE_OK else {
      let error = DatabaseError.capture(handle, code: openRC, operation: "open")
      Log.history.error("\(error.debugDescription, privacy: .public)")
      sqlite3_close(handle)
      handle = nil
      throw error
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
    let rc = sqlite3_exec(handle, sql, nil, nil, nil)
    guard rc == SQLITE_OK else {
      let error = DatabaseError.capture(handle, code: rc, operation: "exec")
      Log.history.debug("\(error.debugDescription, privacy: .public)")
      throw error
    }
  }
  func transaction(_ block: () throws -> Void) throws {
    try exec("BEGIN IMMEDIATE")
    do {
      try block()
      try exec("COMMIT")
    } catch {
      try? exec("ROLLBACK")
      Log.history.error("Transaction rolled back: \(String(describing: error), privacy: .public)")
      throw error
    }
  }
  @discardableResult package func rows(_ query: String, _ args: [String] = []) throws -> [[String]] {
    var statement: OpaquePointer?
    defer { sqlite3_finalize(statement) }
    let prepRC = sqlite3_prepare_v2(handle, query, -1, &statement, nil)
    guard prepRC == SQLITE_OK else {
      let error = DatabaseError.capture(handle, code: prepRC, operation: "prepare")
      Log.history.debug("\(error.debugDescription, privacy: .public)")
      throw error
    }
    for (index, value) in args.enumerated() {
      let bindRC = sqlite3_bind_text(
        statement, Int32(index + 1), value, -1,
        unsafeBitCast(-1, to: sqlite3_destructor_type.self))
      guard bindRC == SQLITE_OK else {
        let error = DatabaseError.capture(handle, code: bindRC, operation: "bind")
        Log.history.debug("\(error.debugDescription, privacy: .public)")
        throw error
      }
    }
    var values = [[String]]()
    while true {
      let stepRC = sqlite3_step(statement)
      switch stepRC {
      case SQLITE_ROW:
        values.append(
          (0..<sqlite3_column_count(statement)).map { column in
            sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
          })
      case SQLITE_DONE: return values
      case SQLITE_INTERRUPT: throw CancellationError()
      default:
        let error = DatabaseError.capture(handle, code: stepRC, operation: "step")
        Log.history.debug("\(error.debugDescription, privacy: .public)")
        throw error
      }
    }
  }
}

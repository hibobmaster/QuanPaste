package import Combine
package import Foundation
import OSLog
import SQLite3
import SwiftUI

extension Notification.Name {
  static let indexChanged = Notification.Name("QuanPasteIndexChanged")
  static let historyQuery = Notification.Name("QuanPasteHistoryQuery")
}

struct HistorySearch: Equatable {
  let revision: Int
  let input: String
  let settled: String
  static func normalize(_ input: String) -> String {
    input.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCompatibilityMapping
  }
  var ready: Bool { settled == input }
  func current(_ displayed: String?) -> Bool { ready && displayed == input }
}

extension HistoryDatabase {
  func migrateSearch() throws {
    try exec(
      """
      CREATE TABLE IF NOT EXISTS ocr(
        id TEXT UNIQUE REFERENCES shots(id) ON DELETE CASCADE,
        body TEXT NOT NULL,
        failed INTEGER NOT NULL
      );
      """)
    do {
      let installed =
        try rows(
          "SELECT count(*) FROM sqlite_master WHERE type='trigger' AND name IN ('ocr_add','ocr_drop')"
        ) == [["2"]]
      try exec("CREATE VIRTUAL TABLE IF NOT EXISTS text_search USING fts5(body,tokenize='trigram')")
      try exec(
        """
        CREATE TRIGGER IF NOT EXISTS ocr_add AFTER INSERT ON ocr BEGIN
          INSERT INTO text_search(rowid,body) VALUES(new.rowid,new.body);
        END;
        CREATE TRIGGER IF NOT EXISTS ocr_drop AFTER DELETE ON ocr BEGIN
          DELETE FROM text_search WHERE rowid=old.rowid;
        END;
        """)
      // The SQLite secure_delete pragma covers ordinary tables. FTS5 has
      // its own deletion policy for old postings in index segments.
      // Repeating the FTS5 command commits a write even when the value hasn't
      // changed. Only trust a persisted setting on engines that support it.
      // If the config cannot be read, still try the command and keep the fallback.
      let protected =
        sqlite3_libversion_number() >= 3_042_000
        && (try? rows("SELECT v FROM text_search_config WHERE k='secure-delete'")) == [["1"]]
      if !protected {
        do {
          try exec("INSERT INTO text_search(text_search,rank) VALUES('secure-delete',1)")
        } catch {
          Log.history.notice(
            "FTS5 secure-delete unsupported; falling back to compactAfterRemoval: \(error.localizedDescription, privacy: .public)"
          )
          compactAfterRemoval = true
        }
      }
      // Reconcile when switching back from a system lacking the tokenizer.
      // Avoid scanning OCR bodies at every startup.
      if !installed {
        try exec(
          """
          DELETE FROM text_search WHERE NOT EXISTS
            (SELECT 1 FROM ocr WHERE ocr.rowid=text_search.rowid AND ocr.body=text_search.body);
          INSERT INTO text_search(rowid,body) SELECT rowid,body FROM ocr
            WHERE rowid NOT IN (SELECT rowid FROM text_search);
          """)
      }
      trigram = true
    } catch {
      Log.history.warning(
        "FTS5 trigram setup failed; falling back to linear scan: \(error.localizedDescription, privacy: .public)")
      try exec("DROP TRIGGER IF EXISTS ocr_add; DROP TRIGGER IF EXISTS ocr_drop")
      trigram = false
      compactAfterRemoval = false
    }
    // An older version might have removed screenshots without foreign keys.
    try exec("DELETE FROM ocr WHERE id NOT IN (SELECT id FROM shots);")
    try exec("DELETE FROM documents WHERE id NOT IN (SELECT id FROM shots);")
    try purgeRemovedTerms()
  }
}

package struct IndexProgress: Equatable {
  package var total = 0
  package var done = 0
  package var failed = 0
  var label: String {
    let suffix = failed == 0 ? "" : tr("index.failed", failed)
    return "OCR  \(done)/\(total)" + suffix
  }
}

extension Store {
  func pendingIndex() throws -> (IndexProgress, [String]) {
    let db = try database()
    let result = try db.rows(
      "SELECT shots.id, coalesce(ocr.failed,-1) FROM shots LEFT JOIN ocr ON shots.id=ocr.id ORDER BY shots.rowid DESC"
    )
    var info = IndexProgress()
    var queue = [String]()
    for row in result where UUID(uuidString: row[0]) != nil {
      info.total += 1
      switch row[1] {
      case "-1": queue.append(row[0])
      case "1": info.failed += 1
      default: info.done += 1
      }
    }
    return (info, queue)
  }
  @discardableResult package func index(_ id: String, text: String?) throws -> Bool {
    try Task.checkCancellation()
    let db = try database()
    // The ID changes on replacement. The transaction checks that the same
    // revision still exists before allowing a delayed Vision result to land.
    let normalized = text?.precomposedStringWithCompatibilityMapping ?? ""
    var committed = false
    try db.transaction {
      guard try !db.rows("SELECT id FROM shots WHERE id=?", [id]).isEmpty else { return }
      try Task.checkCancellation()
      if try !db.rows("SELECT id FROM ocr WHERE id=?", [id]).isEmpty {
        try db.rows("DELETE FROM ocr WHERE id=?", [id])
        try db.purgeRemovedTerms()
      }
      try db.rows(
        "INSERT INTO ocr(id,body,failed) VALUES(?,?,?)", [id, normalized, text == nil ? "1" : "0"])
      committed = true
    }
    return committed
  }
  func clearIndex(failuresOnly: Bool = false) throws {
    try Task.checkCancellation()
    let db = try database()
    try db.transaction {
      if failuresOnly {
        try db.exec("DELETE FROM ocr WHERE failed=1")
        return
      }
      // A disabled index is checked on every launch. Leave empty tables alone.
      let hasText = try !db.rows("SELECT 1 FROM ocr LIMIT 1").isEmpty
      if hasText { try db.exec("DELETE FROM ocr") }
      guard db.trigram else { return }
      // Triggers only remove rows that still have a matching OCR record.
      // Rebuilding FTS without deleting orphans would index them again.
      let orphans = try !db.rows("SELECT 1 FROM text_search LIMIT 1").isEmpty
      if orphans { try db.exec("DELETE FROM text_search") }
      if hasText || orphans {
        try db.exec("INSERT INTO text_search(text_search) VALUES('rebuild')")
      }
    }
  }
  package func search(_ input: String, forceScan: Bool = false) throws -> [Shot] {
    let query = HistorySearch.normalize(input)
    guard !query.isEmpty else { return try entries() }
    let db = try database()
    let rows: [[String]]
    if db.trigram && !forceScan && query.unicodeScalars.count >= 3 {
      let phrase = "\"" + query.replacingOccurrences(of: "\"", with: "\"\"") + "\""
      rows = try db.searchRows(
        "SELECT id,ocr.body FROM text_search JOIN ocr ON ocr.rowid=text_search.rowid WHERE text_search MATCH ?",
        phrase)
    } else {
      rows = try db.searchRows(
        "SELECT id,body FROM ocr WHERE failed=0 AND instr(lower(body),lower(?))>0", query)
    }
    var hits = [String: String]()
    for row in rows {
      try Task.checkCancellation()
      let body = row[1]
      guard let match = body.range(of: query, options: .caseInsensitive) else { continue }
      let left =
        body.index(match.lowerBound, offsetBy: -18, limitedBy: body.startIndex) ?? body.startIndex
      let right =
        body.index(match.upperBound, offsetBy: 35, limitedBy: body.endIndex) ?? body.endIndex
      hits[row[0]] = String(body[left..<right]).replacingOccurrences(of: "\n", with: " ")
    }
    return try entries(matching: hits)
  }
}

@MainActor package final class HistoryIndex: ObservableObject {
  let store: Store
  let preferences: UserDefaults
  @Published package var progress = IndexProgress()
  @Published package var error: String?
  package var task: Task<Void, Never>?
  private var observer: (any NSObjectProtocol)?
  private var active = false
  private var requested = false
  package init(store: Store, preferences: UserDefaults = AppEnvironment.current.preferences) {
    self.store = store
    self.preferences = preferences
  }
  package func start() {
    guard observer == nil else { return }
    observer = NotificationCenter.default.addObserver(
      forName: .shotsChanged, object: nil, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.schedule() }
    }
    configure(enabled: !preferences.bool(forKey: "disableIndex"))
  }
  package func configure(enabled: Bool, rebuild: Bool = false, retry: Bool = false) {
    active = enabled
    task?.cancel()
    requested = false
    error = nil
    task = Task {
      do {
        if !enabled || rebuild || retry {
          try await store.clearIndex(failuresOnly: enabled && retry)
          progress = IndexProgress()
          NotificationCenter.default.post(name: .indexChanged, object: nil)
        }
        try Task.checkCancellation()
        task = nil
        schedule()
      } catch {
        if !Task.isCancelled {
          Log.history.error("History index configuration failed: \(error.localizedDescription, privacy: .public)")
          self.error = error.localizedDescription
          task = nil
        }
      }
    }
  }
  package func schedule() {
    guard active else { return }
    guard task == nil else {
      requested = true
      return
    }
    task = Task(priority: .utility) {
      do {
        repeat {
          requested = false
          let (info, queue) = try await store.pendingIndex()
          try Task.checkCancellation()
          progress = info
          for id in queue {
            try Task.checkCancellation()
            var text: String?
            do {
              let img = try await store.load(id)
              text = try await RecognitionService.shared.recognize(
                img, background: true, codes: false
              ).text
            } catch is CancellationError { throw CancellationError() } catch {
              Log.ocr.warning(
                "Background OCR failed for history entry: \(error.localizedDescription, privacy: .public)")
              text = nil
            }
            try Task.checkCancellation()
            if try await store.index(id, text: text) {
              if text == nil { progress.failed += 1 } else { progress.done += 1 }
              NotificationCenter.default.post(name: .indexChanged, object: nil)
            }
            if requested { break }
          }
        } while requested && !Task.isCancelled
      } catch {
        if !Task.isCancelled {
          Log.history.error("History index scheduling failed: \(error.localizedDescription, privacy: .public)")
          self.error = error.localizedDescription
        }
      }
      if !Task.isCancelled { task = nil }
    }
  }
}

struct IndexSettings: View {
  @ObservedObject var index: HistoryIndex
  @AppStorage("disableIndex") var disabled = false
  var body: some View {
    VStack(spacing: 5) {
      SettingsControl(tr("index.local_text_search")) {
        if !disabled {
          Text(index.progress.label).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
          Menu {
            Button(tr("index.retry_failed")) {
              index.configure(enabled: true, retry: true)
            }
            Button(tr("index.rebuild_index")) {
              index.configure(enabled: true, rebuild: true)
            }
          } label: {
            Image(systemName: "ellipsis.circle")
          }.fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden)
        }
        Toggle(
          "",
          isOn: Binding(
            get: { !disabled },
            set: { value in
              disabled = !value
              index.configure(enabled: value)
            })
        ).labelsHidden().toggleStyle(.switch).controlSize(.small)
      }.settingsCard()
      Text(
        index.error
          ?? tr("index.ocr_text_is_stored")
      ).settingsNote()
    }
  }
}

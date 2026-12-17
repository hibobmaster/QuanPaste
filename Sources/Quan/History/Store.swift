package import AppKit
import CWebP
package import Foundation
import OSLog
import UniformTypeIdentifiers

package struct Export {
  package var format: String
  package var quality: Int
  package var lossy: Bool
  package var directory: URL
  #if QUAN_SANDBOX
    private var folderBookmark: Data?

    static func rememberFolder(_ url: URL, preferences: UserDefaults) throws {
      let data = try url.bookmarkData(options: .withSecurityScope)
      preferences.set(data, forKey: "exportFolderBookmark")
    }

    // A bookmark follows a renamed folder, while the path shown in Settings does not.
    @MainActor static func refreshFolder(_ preferences: UserDefaults) throws {
      guard let data = preferences.data(forKey: "exportFolderBookmark") else { return }
      try accessFolder(data) { url, stale in
        let old = preferences.string(forKey: "path")
        guard stale || old != url.path else { return }
        try rememberFolder(url, preferences: preferences)
        if preferences.string(forKey: "lastSaveDirectory") == old {
          preferences.removeObject(forKey: "lastSaveDirectory")
        }
        preferences.set(url.path, forKey: "path")
      }
    }

    var hasAuthorizedFolder: Bool {
      guard let folderBookmark else { return false }
      return
        (try? Self.accessFolder(folderBookmark) { url, _ in
          var isDir: ObjCBool = false
          return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            && isDir.boolValue && FileManager.default.isWritableFile(atPath: url.path)
        }) == true
    }

    @MainActor static func chooseFolder(
      startingAt currentPath: String?, preferences: UserDefaults
    ) -> URL? {
      let panel = NSOpenPanel()
      panel.canChooseFiles = false
      panel.canChooseDirectories = true
      panel.canCreateDirectories = true
      panel.prompt = tr("integration.choose")
      panel.message = tr("settings.choose_export_folder_prompt")
      if let currentPath, !currentPath.isEmpty {
        panel.directoryURL = URL(fileURLWithPath: currentPath, isDirectory: true)
      }
      NSApp.activate(ignoringOtherApps: true)
      guard panel.runModal() == .OK, let url = panel.url else { return nil }
      do {
        try rememberFolder(url, preferences: preferences)
      } catch {
        Quan.alert(error.localizedDescription)
        return nil
      }
      preferences.set(url.path, forKey: "path")
      preferences.removeObject(forKey: "lastSaveDirectory")
      return url
    }

    @MainActor mutating func authorizeIfNeeded(preferences: UserDefaults) -> Bool {
      if hasAuthorizedFolder { return true }
      guard let url = Self.chooseFolder(startingAt: directory.path, preferences: preferences) else {
        return false
      }
      directory = url
      folderBookmark = preferences.data(forKey: "exportFolderBookmark")
      return true
    }

    @MainActor @discardableResult func revealOrChooseFolder(preferences: UserDefaults) -> URL? {
      if let folderBookmark,
        let resolved = try? Self.accessFolder(
          folderBookmark,
          { url, _ -> URL? in
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
              isDir.boolValue
            else { return nil }
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return url
          })
      {
        return resolved
      }
      return Self.chooseFolder(startingAt: directory.path, preferences: preferences)
    }

    func withDirectory<T>(_ body: (URL) throws -> T) throws -> T {
      guard let folderBookmark else { return try body(directory) }
      return try Self.accessFolder(folderBookmark) { url, _ in try body(url) }
    }

    private static func accessFolder<T>(_ data: Data, _ body: (URL, Bool) throws -> T) throws -> T {
      var stale = false
      let url = try URL(
        resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
        relativeTo: nil, bookmarkDataIsStale: &stale)
      guard url.startAccessingSecurityScopedResource() else {
        throw CocoaError(.fileWriteNoPermission)
      }
      defer { url.stopAccessingSecurityScopedResource() }
      return try body(url, stale)
    }
  #endif

  package init(
    environment: AppEnvironment = .current,
    format: String? = nil,
    quality: Int? = nil,
    lossy: Bool? = nil,
    directory: URL? = nil
  ) {
    let prefs = environment.preferences
    #if QUAN_SANDBOX
      if directory == nil, prefs.string(forKey: "path") != nil {
        folderBookmark = prefs.data(forKey: "exportFolderBookmark")
      }
    #endif
    self.format = format ?? (prefs.string(forKey: "format") ?? "PNG")
    self.quality = quality ?? prefs.integer(forKey: "quality")
    self.lossy = lossy ?? (prefs.string(forKey: "mode") == "LOSSY")
    self.directory =
      directory ?? URL(fileURLWithPath: prefs.string(forKey: "path") ?? environment.picturesPath)
  }

  var basename: String {
    let clock = DateFormatter()
    clock.locale = Locale(identifier: "en_US_POSIX")
    clock.dateFormat = "'QuanPaste_'yyyy-MM-dd_HH-mm-ss"
    return clock.string(from: Date())
  }
  var fileExtension: String {
    Rules.options(format: format, quality: 90, lossy: false).format.ext
  }
  func startingDirectory(_ prefs: UserDefaults = AppEnvironment.current.preferences) -> URL {
    let fm = FileManager.default
    if let path = prefs.string(forKey: "lastSaveDirectory") {
      var folder: ObjCBool = false
      if fm.fileExists(atPath: path, isDirectory: &folder), folder.boolValue,
        fm.isWritableFile(atPath: path)
      {
        return URL(fileURLWithPath: path, isDirectory: true)
      }
    }
    return directory
  }
  @MainActor func saveAs(_ image: CGImage, environment: AppEnvironment = .current) async throws
    -> URL?
  {
    try await saveAs(
      image, store: environment.store, preferences: environment.preferences,
      defaultPicturesPath: environment.picturesPath)
  }
  @MainActor func saveAs(
    _ image: CGImage, store: Store,
    preferences: UserDefaults = AppEnvironment.current.preferences,
    defaultPicturesPath: String = AppEnvironment.current.picturesPath
  ) async throws -> URL? {
    let config = fitting(image)
    guard
      let url = config.destination(
        preferences: preferences, defaultPicturesPath: defaultPicturesPath)
    else { return nil }
    try await store.export(image, config, to: url, prefs: preferences)
    return url
  }
  @MainActor func destination(
    preferences: UserDefaults = AppEnvironment.current.preferences,
    defaultPicturesPath: String = AppEnvironment.current.picturesPath
  ) -> URL? {
    let panel = NSSavePanel()
    let folder = startingDirectory(preferences)
    if folder.path == defaultPicturesPath {
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    panel.directoryURL = folder
    panel.canCreateDirectories = true
    panel.allowedContentTypes = [UTType(filenameExtension: fileExtension) ?? .png]
    panel.nameFieldStringValue = basename + "." + fileExtension
    NSApp.activate(ignoringOtherApps: true)
    return panel.runModal() == .OK ? panel.url : nil
  }
}
package enum Codec {
  package static func encode(_ image: CGImage, _ config: Export) throws -> Data {
    let opt = Rules.options(
      format: config.format, quality: config.quality, lossy: config.lossy)
    let w = image.width
    let h = image.height
    let rect = CGRect(x: 0, y: 0, width: w, height: h)
    guard
      let space = CGColorSpace(name: CGColorSpace.sRGB),
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else {
      Log.export.error(
        "Failed to create sRGB bitmap context for encoding \(w, privacy: .public)x\(h, privacy: .public)")
      throw CocoaError(.fileWriteUnknown)
    }
    if !opt.preserveAlpha {
      ctx.setFillColor(CGColor.white)
      ctx.fill(rect)
    }
    ctx.draw(image, in: rect)
    if opt.format.ext == "webp" {
      guard let rawData = ctx.data else {
        Log.export.error("Bitmap context backing data unavailable for WebP encoding")
        throw CocoaError(.fileWriteUnknown)
      }
      let p = rawData.assumingMemoryBound(to: UInt8.self)
      for i in stride(from: 0, to: w * h * 4, by: 4) {
        let a = Int(p[i + 3])
        if a > 0 && a < 255 {
          for j in i...i + 2 { p[j] = UInt8(clamping: (Int(p[j]) * 255 + a / 2) / a) }
        }
      }
      var bytes: UnsafeMutablePointer<UInt8>?
      let size =
        opt.webpMode == .lossy
        ? WebPEncodeRGBA(p, Int32(w), Int32(h), Int32(w * 4), Float(opt.quality), &bytes)
        : WebPEncodeLosslessRGBA(p, Int32(w), Int32(h), Int32(w * 4), &bytes)
      guard size > 0, let bytes else {
        Log.export.error(
          "WebP encoding failed for \(w, privacy: .public)x\(h, privacy: .public) (lossy=\(opt.webpMode == .lossy, privacy: .public))"
        )
        throw CocoaError(.fileWriteUnknown)
      }
      return Data(bytesNoCopy: bytes, count: size, deallocator: .custom { p, _ in WebPFree(p) })
    }
    let out = NSMutableData()
    let type: UTType = opt.preserveAlpha ? .png : .jpeg
    guard let dst = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil),
      let rgb = ctx.makeImage()
    else {
      Log.export.error("Failed to create image destination for \(type.identifier, privacy: .public)")
      throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(
      dst, rgb,
      [kCGImageDestinationLossyCompressionQuality: Double(opt.quality) / 100] as CFDictionary)
    guard CGImageDestinationFinalize(dst) else {
      Log.export.error("Failed to finalize image destination for \(type.identifier, privacy: .public)")
      throw CocoaError(.fileWriteUnknown)
    }
    return out as Data
  }
  package static func read(_ url: URL) throws -> CGImage {
    if url.pathExtension.lowercased() == "webp" {
      let data = try Data(contentsOf: url)
      return try data.withUnsafeBytes { raw in
        var w: Int32 = 0
        var h: Int32 = 0
        guard let p = WebPDecodeRGBA(raw.bindMemory(to: UInt8.self).baseAddress, data.count, &w, &h)
        else {
          Log.export.error("Failed to decode WebP image (\(data.count, privacy: .public) bytes)")
          throw CocoaError(.fileReadCorruptFile)
        }
        // Give the provider ownership of the decoder's pixel buffer. Avoid
        // duplicating the full image when pinning large WebP files.
        guard
          let src = CGDataProvider(
            dataInfo: nil, data: p, size: Int(w) * Int(h) * 4,
            releaseData: { _, bytes, _ in WebPFree(UnsafeMutableRawPointer(mutating: bytes)) })
        else {
          WebPFree(p)
          Log.export.error("Failed to allocate CGDataProvider for WebP image")
          throw CocoaError(.fileReadCorruptFile)
        }
        guard
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let image = CGImage(
            width: Int(w), height: Int(h), bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: Int(w) * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: src,
            decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else {
          Log.export.error("Failed to create CGImage from decoded WebP buffer")
          throw CocoaError(.fileReadCorruptFile)
        }
        return image
      }
    }
    guard let s = CGImageSourceCreateWithURL(url as CFURL, nil),
      let img = CGImageSourceCreateImageAtIndex(
        s, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    else {
      Log.export.error("Failed to decode image with extension \(url.pathExtension, privacy: .public)")
      throw CocoaError(.fileReadCorruptFile)
    }
    return img
  }
  package static func save(_ img: CGImage, _ config: Export) throws -> URL {
    #if QUAN_SANDBOX
      return try config.withDirectory { try save(img, config, in: $0) }
    #else
      return try save(img, config, in: config.directory)
    #endif
  }

  private static func save(_ img: CGImage, _ config: Export, in dir: URL) throws -> URL {
    let fm = FileManager.default
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    let temp = dir.appendingPathComponent("." + UUID().uuidString)
    defer { try? fm.removeItem(at: temp) }
    try encode(img, config).write(to: temp, options: .withoutOverwriting)
    let name = config.basename
    let ext = config.fileExtension
    var i = 0
    while true {
      let dest = dir.appendingPathComponent(name + (i == 0 ? "" : "_\(i)") + "." + ext)
      if renamex_np(temp.path, dest.path, UInt32(RENAME_EXCL)) == 0 { return dest }
      if errno != EEXIST { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
      i += 1
    }
  }
}
package actor Store {
  package let root: URL
  package init(_ root: URL) { self.root = root }
  private func writeExport(_ img: CGImage, _ config: Export, to url: URL) throws {
    try Codec.encode(img, config).write(to: url, options: .atomic)
  }
  nonisolated func export(
    _ img: CGImage, _ config: Export, to url: URL,
    prefs: UserDefaults = AppEnvironment.current.preferences
  ) async throws {
    try await writeExport(img, config, to: url)
    prefs.set(url.deletingLastPathComponent().path, forKey: "lastSaveDirectory")
  }
  private var connection: HistoryDatabase?
  func database() throws -> HistoryDatabase {
    if let connection { return connection }
    let db = try HistoryDatabase(root)
    for row in try db.rows("SELECT id FROM cleanup") { try? finishCleanup(row[0], db) }
    connection = db
    return db
  }
  package func ids() throws -> [String] {
    let db: HistoryDatabase
    do { db = try database() } catch {
      Log.history.warning(
        "Writable history database failed; falling back to read-only: \(error.localizedDescription, privacy: .public)")
      // A failed migration rolls back. Keep browsing v0.3 images without
      // caching this read-only connection, so the next operation can retry.
      db = try HistoryDatabase(root, readOnly: true)
    }
    return try db.rows("SELECT id FROM shots ORDER BY rowid DESC").map { $0[0] }.filter {
      UUID(uuidString: $0) != nil
    }
  }
  func file(_ id: String, _ thumb: Bool) throws -> URL {
    guard UUID(uuidString: id) != nil else { throw CocoaError(.fileReadInvalidFileName) }
    return root.appendingPathComponent(thumb ? "thumbnails/\(id).webp" : "images/\(id).png")
  }
  func storedBytes(_ ids: [String]) throws -> Int64 {
    var total: Int64 = 0
    for id in ids {
      try Task.checkCancellation()
      for thumbnail in [false, true] {
        let url = try file(id, thumbnail)
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
          throw CocoaError(.fileReadUnknown)
        }
        total += Int64(size)
      }
      for file in try documentFiles(id) {
        if let bytes = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize {
          total += Int64(bytes)
        }
      }
    }
    return total
  }
  func load(_ id: String, _ thumb: Bool = false) throws -> CGImage {
    try Task.checkCancellation()
    return try Codec.read(file(id, thumb))
  }
  func remove(_ id: String) throws {
    let db = try database()
    try db.transaction {
      try db.rows("INSERT OR IGNORE INTO cleanup VALUES(?)", [id])
      try db.rows("DELETE FROM shots WHERE id=?", [id])
      try db.purgeRemovedTerms()
    }
    try finishCleanup(id, db)
  }
  package func trim(_ limit: Int) throws {
    let rows = try ids()
    for id in rows.dropFirst(Rules.retained(count: rows.count, limit: limit)) { try remove(id) }
  }
  // A fresh ID is also a new revision. Stale readers cannot reopen a replaced source.
  @discardableResult func replace(
    _ old: String, with image: CGImage, snapshot: EditableSnapshot? = nil
  ) throws -> String? {
    guard try ids().contains(old) else { return nil }
    let new = UUID().uuidString.lowercased()
    try add(image, limit: Int.max, id: new, snapshot: snapshot, replacing: old)
    return new
  }
  package func add(
    _ img: CGImage, limit: Int, id: String = UUID().uuidString.lowercased(),
    snapshot: EditableSnapshot? = nil, replacing: String? = nil
  ) throws {
    guard limit > 0 else { return }
    guard UUID(uuidString: id) != nil, !(try ids()).contains(id) else {
      throw CocoaError(.fileWriteFileExists)
    }
    let ratio = min(1, 320.0 / Double(max(img.width, img.height)))
    let w = max(1, Int(Double(img.width) * ratio))
    let h = max(1, Int(Double(img.height) * ratio))
    guard
      let space = CGColorSpace(name: CGColorSpace.sRGB),
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else {
      Log.history.error("Failed to create sRGB thumbnail context \(w, privacy: .public)x\(h, privacy: .public)")
      throw CocoaError(.fileWriteUnknown)
    }
    ctx.interpolationQuality = .high
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    guard let small = ctx.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    let db = try database()
    // Record incomplete file writes for recovery after an interrupted save.
    try db.rows("INSERT INTO cleanup VALUES(?)", [id])
    do {
      for thumb in [false, true] {
        let url = try file(id, thumb)
        try FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Codec.encode(
          thumb ? small : img, Export(format: thumb ? "WEBP" : "PNG", quality: 80, lossy: thumb)
        ).write(to: url, options: .atomic)
      }
      if let snapshot { try write(snapshot, id: id) }
      try db.transaction {
        try db.rows("INSERT INTO shots VALUES(?)", [id])
        if snapshot != nil { try db.rows("INSERT INTO documents VALUES(?,1)", [id]) }
        try db.rows("DELETE FROM cleanup WHERE id=?", [id])
        if let old = replacing {
          try db.rows("INSERT INTO cleanup VALUES(?)", [old])
          try db.rows("DELETE FROM shots WHERE id=?", [old])
          try db.purgeRemovedTerms()
        }
      }
    } catch {
      Log.history.error("Failed to add history entry: \(error.localizedDescription, privacy: .public)")
      try? finishCleanup(id, db)
      throw error
    }
    if let old = replacing { try finishCleanup(old, db) }
    try trim(limit)
  }
}

package struct Shot: Identifiable, Equatable {
  package let id: String
  let date: Date?
  package var snippet: String? = nil
  var day: Date? { date.map { Calendar.current.startOfDay(for: $0) } }
}
extension Store {
  func entries(matching hits: [String: String]? = nil) throws -> [Shot] {
    try ids().filter { hits == nil || hits?[$0] != nil }.map { id in
      try Task.checkCancellation()
      let info = try? file(id, false).resourceValues(forKeys: [
        .creationDateKey, .contentModificationDateKey,
      ])
      return Shot(
        id: id, date: info?.creationDate ?? info?.contentModificationDate, snippet: hits?[id])
    }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
  }
  func deleteConfirmed(_ targets: [String], keeping limit: Int?) throws {
    if let limit, Array(try ids().dropFirst(limit)) != targets {
      throw CocoaError(.fileWriteFileExists)
    }
    for id in targets { try remove(id) }
  }
}

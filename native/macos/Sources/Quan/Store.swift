import AppKit
import CWebP
import QuanPasteCore
import UniformTypeIdentifiers

let dataRoot =
  VerificationScope.current?.root
  ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
  .appendingPathComponent("QuanPaste")
let pictures =
  VerificationScope.current?.root.appendingPathComponent("exports").path ?? NSHomeDirectory()
  + "/Pictures/QuanPaste"
struct Export {
  var format = defaults.string(forKey: "format") ?? "PNG"
  var quality = defaults.integer(forKey: "quality")
  var lossy = defaults.string(forKey: "mode") == "LOSSY"
  var directory = URL(fileURLWithPath: defaults.string(forKey: "path") ?? pictures)

  var basename: String {
    let clock = DateFormatter()
    clock.locale = Locale(identifier: "en_US_POSIX")
    clock.dateFormat = "'QuanPaste_'yyyy-MM-dd_HH-mm-ss"
    return clock.string(from: Date())
  }
  var fileExtension: String {
    Rules.shared.options(format: format, quality: 90, lossy: false).format.ext
  }
  func startingDirectory(_ prefs: UserDefaults = defaults) -> URL {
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
  @MainActor func saveAs(_ image: CGImage, store: Store) async throws -> URL? {
    let config = fitting(image)
    guard let url = config.destination() else { return nil }
    try await store.export(image, config, to: url)
    return url
  }
  @MainActor func destination() -> URL? {
    let panel = NSSavePanel()
    let folder = startingDirectory()
    if folder.path == pictures {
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
enum Codec {
  static func encode(_ image: CGImage, _ config: Export) throws -> Data {
    let opt = Rules.shared.options(
      format: config.format, quality: Int32(clamping: config.quality), lossy: config.lossy)
    let w = image.width
    let h = image.height
    let rect = CGRect(x: 0, y: 0, width: w, height: h)
    guard
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CocoaError(.fileWriteUnknown) }
    if !opt.preserveAlpha {
      ctx.setFillColor(CGColor.white)
      ctx.fill(rect)
    }
    ctx.draw(image, in: rect)
    if opt.format.ext == "webp" {
      let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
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
      guard size > 0, let bytes else { throw CocoaError(.fileWriteUnknown) }
      return Data(bytesNoCopy: bytes, count: size, deallocator: .custom { p, _ in WebPFree(p) })
    }
    let out = NSMutableData()
    let type: UTType = opt.preserveAlpha ? .png : .jpeg
    guard let dst = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil),
      let rgb = ctx.makeImage()
    else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(
      dst, rgb,
      [kCGImageDestinationLossyCompressionQuality: Double(opt.quality) / 100] as CFDictionary)
    guard CGImageDestinationFinalize(dst) else { throw CocoaError(.fileWriteUnknown) }
    return out as Data
  }
  static func read(_ url: URL) throws -> CGImage {
    if url.pathExtension.lowercased() == "webp" {
      let data = try Data(contentsOf: url)
      return try data.withUnsafeBytes { raw in
        var w: Int32 = 0
        var h: Int32 = 0
        guard let p = WebPDecodeRGBA(raw.bindMemory(to: UInt8.self).baseAddress, data.count, &w, &h)
        else { throw CocoaError(.fileReadCorruptFile) }
        // Give the provider ownership of the decoder's pixel buffer. Avoid
        // duplicating the full image when pinning large WebP files.
        guard
          let src = CGDataProvider(
            dataInfo: nil, data: p, size: Int(w) * Int(h) * 4,
            releaseData: { _, bytes, _ in WebPFree(UnsafeMutableRawPointer(mutating: bytes)) })
        else {
          WebPFree(p)
          throw CocoaError(.fileReadCorruptFile)
        }
        guard
          let image = CGImage(
            width: Int(w), height: Int(h), bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: Int(w) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: src,
            decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw CocoaError(.fileReadCorruptFile) }
        return image
      }
    }
    guard let s = CGImageSourceCreateWithURL(url as CFURL, nil),
      let img = CGImageSourceCreateImageAtIndex(
        s, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    else { throw CocoaError(.fileReadCorruptFile) }
    return img
  }
  static func save(_ img: CGImage, _ config: Export) throws -> URL {
    let fm = FileManager.default
    let dir = config.directory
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
actor Store {
  static let shared = Store(dataRoot)
  let root: URL
  init(_ root: URL) { self.root = root }
  func export(_ img: CGImage, _ config: Export, to url: URL, prefs: UserDefaults = defaults) throws
  {
    try Codec.encode(img, config).write(to: url, options: .atomic)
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
  func ids() throws -> [String] {
    let db: HistoryDatabase
    do { db = try database() } catch {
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
  func trim(_ limit: Int) throws {
    let rows = try ids()
    for id in rows.dropFirst(
      Int(Rules.shared.retained(count: Int32(rows.count), limit: Int32(clamping: limit))))
    { try remove(id) }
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
  func add(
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
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CocoaError(.fileWriteUnknown) }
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
      try? finishCleanup(id, db)
      throw error
    }
    if let old = replacing { try finishCleanup(old, db) }
    try trim(limit)
  }
}

struct Shot: Identifiable, Equatable {
  let id: String
  let date: Date?
  var snippet: String? = nil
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

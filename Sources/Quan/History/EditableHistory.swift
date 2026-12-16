package import AppKit
package import Foundation

package struct EditableSnapshot {
  package struct Metadata: Codable {
    let scale: CGFloat
    package let annotations: [Annotation]
    let frame: FrameStyle
  }
  let base: CGImage
  package let metadata: Metadata
  package var document: ImageDocument {
    ImageDocument(source: base, scale: metadata.scale, annotations: metadata.annotations)
  }
}

package extension EditorSession {
  /// Serialize only the selected pixels. Bake masks and intersecting objects
  /// into the bitmap, including all layers below a baked object to preserve z-order.
  func snapshot(_ bounds: CGRect, style: FrameStyle) -> EditableSnapshot? {
    let r = bounds.integral.intersection(document.full)
    guard !r.isEmpty else { return nil }
    let marks = document.annotations
    let masks = marks.filter { $0.tool == .redact }
    let lastBaked = marks.lastIndex { mark in
      guard mark.tool != .redact else { return false }
      let padding = document.scale * max(4, mark.style.width)
      let area = mark.visualBox(document.scale).insetBy(dx: -padding, dy: -padding)
      return !r.contains(area)
        || masks.contains(where: { $0.renderBounds(document.scale).intersects(area) })
        || (!masks.isEmpty && mark.tool.filtered)
    }
    let split = lastBaked.map { $0 + 1 } ?? 0
    var bottom = document
    bottom.annotations = marks.prefix(split).filter { $0.tool != .redact } + masks
    guard let base = EditorSession(bottom).crop(r) else { return nil }
    let editable = marks.dropFirst(split).filter { $0.tool != .redact }.map { mark in
      var copy = mark
      copy.points = mark.points.map { CGPoint(x: $0.x - r.minX, y: $0.y - r.minY) }
      return copy
    }
    return EditableSnapshot(
      base: base, metadata: .init(scale: document.scale, annotations: editable, frame: style))
  }
}

package extension Store {
  func documentFiles(_ id: String) throws -> [URL] {
    guard UUID(uuidString: id) != nil else { throw CocoaError(.fileReadInvalidFileName) }
    return ["png", "json"].map { root.appendingPathComponent("documents/\(id).\($0)") }
  }
  func write(_ snapshot: EditableSnapshot, id: String) throws {
    let files = try documentFiles(id)
    try FileManager.default.createDirectory(
      at: files[0].deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    try Codec.encode(snapshot.base, Export(format: "PNG")).write(to: files[0], options: .atomic)
    try JSONEncoder().encode(snapshot.metadata).write(to: files[1], options: .atomic)
  }
  func editable(_ id: String) throws -> EditableSnapshot? {
    guard let db = try? database(),
      try !db.rows("SELECT id FROM documents WHERE id=? AND format=1", [id]).isEmpty
    else { return nil }
    let files = try documentFiles(id)
    guard let data = try? Data(contentsOf: files[1]),
      let meta = try? JSONDecoder().decode(EditableSnapshot.Metadata.self, from: data),
      meta.scale.isFinite, meta.scale > 0,
      meta.annotations.allSatisfy({ !$0.points.isEmpty && $0.tool != .redact }),
      let image = try? Codec.read(files[0])
    else { return nil }
    return EditableSnapshot(base: image, metadata: meta)
  }
  func deleteFiles(_ id: String) throws {
    let paths = try [file(id, true), file(id, false)] + documentFiles(id)
    for url in paths where FileManager.default.fileExists(atPath: url.path) {
      try FileManager.default.removeItem(at: url)
    }
  }
  func finishCleanup(_ id: String, _ db: HistoryDatabase) throws {
    guard UUID(uuidString: id) != nil, try db.rows("SELECT id FROM shots WHERE id=?", [id]).isEmpty
    else { return }
    try deleteFiles(id)
    try db.rows("DELETE FROM cleanup WHERE id=?", [id])
  }
}

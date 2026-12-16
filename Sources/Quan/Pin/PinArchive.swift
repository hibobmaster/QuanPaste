package import AppKit
package import Foundation
import OSLog

package struct PinState: Codable, Sendable {
  let id: UUID
  var group: String
  var rank: Int?
  var frame: CGRect
  let thumbnail: CGRect?
  let size: CGSize
  let style: PinTransform
  let locked: Bool
  let alpha: CGFloat
  let onTop: Bool
  let allSpaces: Bool
  let clickThrough: Bool
  let visible: Bool
  let card: Int?
  package let sourceID: String?
  @MainActor init?(_ pin: Pin, visible: Bool? = nil) {
    guard let w = pin.window else { return nil }
    id = pin.id
    group = pin.groupName
    frame = w.frame
    thumbnail = pin.thumbnailFrame
    size = pin.image.size
    style = pin.transform
    locked = pin.locked
    alpha = w.alphaValue
    onTop = w.level == .floating
    allSpaces = w.collectionBehavior.contains(.canJoinAllSpaces)
    clickThrough = w.ignoresMouseEvents
    self.visible = visible ?? w.isVisible
    card = pin.card
    sourceID = pin.sourceID
  }
  static func fit(_ frame: CGRect, within screens: [CGRect]) -> CGRect {
    guard let main = screens.first else { return frame }
    if screens.contains(where: { $0.contains(frame) }) { return frame }
    let screen = screens.first(where: { $0.contains(frame.center) }) ?? main
    let factor = min(1, screen.width / max(1, frame.width), screen.height / max(1, frame.height))
    let w = max(1, frame.width * factor)
    let h = max(1, frame.height * factor)
    return CGRect(
      x: max(screen.minX, min(screen.maxX - w, frame.minX)),
      y: max(screen.minY, min(screen.maxY - h, frame.minY)), width: w, height: h)
  }
  @MainActor func restore(_ cg: CGImage, agent: Agent) {
    let screens = NSScreen.screens.map(\.visibleFrame)
    let safe = Self.fit(frame, within: screens)
    let p = agent.pin(NSImage(cgImage: cg, size: size), at: safe.origin, id: id, show: false)
    guard let w = p.window else { return }
    p.groupName = group
    p.transform = style
    p.locked = locked
    p.thumbnailFrame = thumbnail.map { Self.fit($0, within: screens) }
    p.card = card
    p.sourceID = sourceID
    w.setFrame(safe, display: false)
    w.alphaValue = max(0.1, min(1, alpha))
    w.level = onTop ? .floating : .normal
    if !allSpaces { w.collectionBehavior.remove(.canJoinAllSpaces) }
    w.ignoresMouseEvents = clickThrough
    if visible { w.orderFrontRegardless() }
  }
}

package struct PinArchive: Sendable {
  package let directory: URL
  package init(directory: URL) { self.directory = directory }
  private func url(_ id: UUID, _ ext: String) -> URL {
    directory.appendingPathComponent(id.uuidString + "." + ext)
  }
  func write(_ state: PinState, image: CGImage?) throws {
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    if let image {
      try Codec.encode(image, Export(format: "PNG")).write(
        to: url(state.id, "png"), options: .atomic)
    }
    try JSONEncoder().encode(state).write(to: url(state.id, "json"), options: .atomic)
  }
  func remove(_ id: UUID) throws {
    for ext in ["json", "png"] {
      let target = url(id, ext)
      if FileManager.default.fileExists(atPath: target.path) {
        try FileManager.default.removeItem(at: target)
      }
    }
  }
  func clear() throws {
    guard FileManager.default.fileExists(atPath: directory.path) else { return }
    try FileManager.default.removeItem(at: directory)
  }
  package func load() throws -> [(PinState, CGImage)] {
    guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
    return try FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil
    ).compactMap { file in
      guard file.pathExtension == "json" else { return nil }
      do {
        let data = try Data(contentsOf: file)
        let record = try JSONDecoder().decode(PinState.self, from: data)
        guard file.lastPathComponent == url(record.id, "json").lastPathComponent,
          record.size.width > 0, record.size.height > 0
        else {
          Log.pin.warning("Skipping invalid pin archive record metadata")
          return nil
        }
        let image = try Codec.read(url(record.id, "png"))
        return (record, image)
      } catch {
        Log.pin.warning("Skipping unreadable pin archive entry: \(error.localizedDescription, privacy: .public)")
        return nil
      }
    }
  }
}
extension PinManager {
  @MainActor package func enableRestoration(
    _ enabled: Bool, archive: PinArchive? = nil, load: Bool = false
  ) {
    let targetArchive = archive ?? environment.pinArchive
    pendingWrite?.cancel()
    self.archive = nil
    do {
      if enabled {
        if load {
          let entries = try disk.sync(execute: { try targetArchive.load() })
          for (state, image) in entries {
            state.restore(image, agent: environment.agent)
          }
          restoreOrder(entries.map { $0.0 })
          Log.pin.info("Restored \(entries.count, privacy: .public) archived pins")
        }
        self.archive = targetArchive
        items.forEach { $0.needsArchiveImage = true }
        saveSession()
      } else {
        try disk.sync { try targetArchive.clear() }
      }
    } catch {
      Log.pin.error("Pin restoration operation failed: \(error.localizedDescription, privacy: .public)")
      alert(error.localizedDescription)
    }
  }
  func changed() {
    guard archive != nil else { return }
    pendingWrite?.cancel()
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated { self?.saveSession() }
    }
    pendingWrite = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
  }
  @MainActor package func saveSession() {
    guard let archive else { return }
    let order = groupOrder.isEmpty ? [] : groups
    for pin in items where !redacting.contains(pin.id) {
      let visible = solo == nil ? nil : beforeSolo.contains(pin.id)
      guard var record = PinState(pin, visible: visible) else { continue }
      record.rank = order.firstIndex(of: record.group)
      let state = record
      let picture = pin.needsArchiveImage ? pin.base : nil
      if pin.needsArchiveImage && picture == nil { continue }
      pin.needsArchiveImage = false
      disk.async { [weak pin] in
        do { try archive.write(state, image: picture) } catch {
          Log.pin.error("Failed to save pin archive entry: \(error.localizedDescription, privacy: .public)")
          Task { @MainActor [weak pin] in
            pin?.needsArchiveImage = true
            alert(error.localizedDescription)
          }
        }
      }
    }
  }
  func discard(_ id: UUID) {
    guard let archive else { return }
    do { try disk.sync { try archive.remove(id) } } catch {
      Log.pin.error("Failed to remove pin archive entry: \(error.localizedDescription, privacy: .public)")
      alert(error.localizedDescription)
    }
  }
}

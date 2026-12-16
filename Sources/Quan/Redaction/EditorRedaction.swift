import AppKit

extension RecognitionService {
  func detect(_ image: CGImage, in region: CGRect, using detector: SensitiveDetector) async throws
    -> [Annotation]
  {
    guard !detector.enabled.isEmpty else { return [] }
    let result = try await recognize(
      image, codes: !detector.enabled.isDisjoint(with: [.qrCode, .barcode]), locations: true)
    try Task.checkCancellation()
    return detector.masks(in: result, region: region)
  }
}

package extension Editor {
  func maskSensitive() {
    guard let r = selection?.integral.intersection(full), let img = crop(), maskTask == nil else {
      return
    }
    let detector = SensitiveDetector()
    RecognitionPanel.shared.close()
    maskInfo = tr("redaction.scanning_esc_cancels")
    needsDisplay = true
    maskTask = Task { @MainActor [weak self] in
      do {
        let masks = try await RecognitionService.shared.detect(img, in: r, using: detector)
        try Task.checkCancellation()
        guard let self else { return }
        if !masks.isEmpty {
          session.checkpoint()
          marks += masks
          tool = .move
          session.selected = []
        }
        maskInfo =
          masks.isEmpty
          ? tr("redaction.no_new_matches_check")
          : reviewLabel()
        maskTask = nil
        needsDisplay = true
      } catch {
        guard let self, !Task.isCancelled else { return }
        maskTask = nil
        maskInfo = tr("redaction.scan_failed_check_manually")
        needsDisplay = true
      }
    }
  }
  var masksInSelection: [Annotation] {
    marks.filter {
      $0.tool == .redact && !$0.box.isEmpty
        && $0.renderBounds(session.document.scale).intersects(selection ?? full)
    }
  }
  func reviewLabel() -> String {
    let masks = masksInSelection
    if masks.isEmpty {
      return tr("redaction.no_masks_remain_review")
    }
    if let index = masks.firstIndex(where: { session.selected.contains($0.id) }) {
      return tr("redaction.mask_tab_for_next", index + 1, masks.count)
    }
    return tr("redaction.masked_tab_to_review", masks.count)
  }
  func reviewMask(backwards: Bool) -> Bool {
    let list = masksInSelection
    guard !list.isEmpty, draft == nil, moving == nil, initial == nil else { return false }
    let index = list.firstIndex(where: { session.selected.contains($0.id) }) ?? (backwards ? 0 : -1)
    let mark = list[(index + (backwards ? -1 : 1) + list.count) % list.count]
    session.selected = [mark.id]
    tool = .move
    if var canvas, !canvas.visiblePixels.contains(mark.renderBounds(session.document.scale)) {
      canvas.origin = CGPoint(
        x: canvas.viewport.midX - mark.box.midX / canvas.scale,
        y: canvas.viewport.midY - mark.box.midY / canvas.scale)
      canvas.clamp()
      self.canvas = canvas
    }
    maskInfo = reviewLabel()
    needsDisplay = true
    return true
  }
  var maskMessage: String? {
    var message = maskInfo
    if maskTask == nil && (styleTool == .blur || styleTool == .mosaic) {
      message = tr("redaction.use_solid_black_for")
    }
    return message
  }
  func drawMaskInfo() {
    guard canvas == nil, let maskInfo = maskMessage else { return }
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white,
    ]
    let width = ceil(maskInfo.size(withAttributes: attrs).width) + 22
    let rect = CGRect(
      x: bounds.midX - width / 2, y: bar.midY > bounds.midY ? 20 : bounds.maxY - 52, width: width,
      height: 32)
    NSColor(white: 0.13, alpha: 0.96).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
    maskInfo.draw(at: CGPoint(x: rect.minX + 11, y: rect.minY + 8), withAttributes: attrs)
  }
  var masked: Bool { marks.contains { $0.tool == .redact && !$0.box.isEmpty } }
  func approveReplacement(_ prompt: @MainActor (String, String, String) -> Bool) -> Bool {
    guard masked, sourcePin != nil || sourceID != nil else { return true }
    return prompt(
      tr("redaction.permanently_replace_the_source"),
      tr("redaction.the_source_and_linked"),
      tr("redaction.replace"))
  }
}

extension Editor {
  /// A confirmed replacement is irreversible even if a later handoff fails.
  /// Detach recovery copies before awaiting the database so a queued session
  /// write, quit or restart cannot bring back the old pixels.
  func replaceSources(
    with image: CGImage, display: NSImage, snapshot: EditableSnapshot?,
    limit: Int, store: Store? = nil
  ) async throws -> String? {
    let targetStore = store ?? environment.store
    RecognitionPanel.shared.close()
    let manager = environment.agent.pinManager
    let old = sourceID
    let pins = manager.items.filter { $0 === sourcePin || (old != nil && $0.sourceID == old) }
    manager.redacting.formUnion(pins.map(\.id))
    defer {
      manager.redacting.subtract(pins.map(\.id))
      manager.saveSession()
    }
    if let archive = manager.archive {
      for pin in pins {
        pin.needsArchiveImage = true
        try manager.disk.sync { try archive.remove(pin.id) }
      }
    }
    var revision: String?
    if let old {
      revision = try await targetStore.replace(old, with: image, snapshot: snapshot)
    }
    if revision == nil, limit > 0 {
      let id = UUID().uuidString.lowercased()
      try await targetStore.add(image, limit: limit, id: id, snapshot: snapshot)
      revision = id
    }
    for pin in pins {
      pin.card = nil
      pin.thumbnailFrame = nil
      pin.transform = PinTransform()
      pin.image = display
      pin.sourceID = revision
      let width = pin.bounds.width
      pin.resize(
        CGSize(width: width, height: width * display.size.height / max(1, display.size.width)))
      if let w = pin.window {
        w.setFrame(
          PinState.fit(w.frame, within: NSScreen.screens.map(\.visibleFrame)), display: true)
      }
    }
    // Replace the editor's own undo roots too. In particular, a failed
    // external open must never leave an undoable mask behind.
    let scale = session.document.scale
    session.document = ImageDocument(source: image, scale: scale, selection: image.pixelBounds)
    session.selected.removeAll()
    session.draft = nil
    session.undo.removeAll()
    session.redo.removeAll()
    moving = nil
    original = nil
    board = .original
    frameStyle = .plain
    maskInfo = nil
    sourceID = revision
    canvas = Canvas(image: image.pixelBounds.size, frame: bounds, scale: scale)
    choices = [image.pixelBounds]
    candidate = 0
    needsDisplay = true
    NotificationCenter.default.post(name: .shotsChanged, object: nil)
    return revision
  }
}

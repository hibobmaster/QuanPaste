import AppKit

struct InlineTextSession {
  var editingID: UUID?
  var originalMark: Annotation?
  var anchorTopLeft: CGPoint
  var angle: CGFloat
  var style: AnnotationStyle
  let overlay: InlineTextOverlayView
}

extension Editor {
  func beginInlineText(at imagePoint: CGPoint) {
    if inlineText != nil { commitInlineText() }
    session.selected = []
    session.lastCommittedID = nil
    let currentStyle = palette.load(.text)
    let docScale = session.document.scale
    let lineH = TextLayout.singleLineHeight(for: currentStyle, scale: docScale)
    let leftX = max(0, min(full.width - 20 * docScale, imagePoint.x))
    let topY = max(lineH, min(full.height, imagePoint.y + lineH / 2))
    startInlineSession(
      editingID: nil,
      originalMark: nil,
      text: "",
      runs: nil,
      anchorTopLeft: CGPoint(x: leftX, y: topY),
      angle: 0,
      style: currentStyle
    )
  }

  func beginInlineText(editing mark: Annotation) {
    guard mark.tool == .text else { return }
    if inlineText != nil { commitInlineText() }
    session.selected = []
    session.lastCommittedID = nil
    let docScale = session.document.scale
    let rect = TextLayout.textRect(
      origin: mark.first, text: mark.text, style: mark.style, runs: mark.textRuns, scale: docScale)
    session.hiddenID = mark.id
    startInlineSession(
      editingID: mark.id,
      originalMark: mark,
      text: mark.text,
      runs: mark.textRuns,
      anchorTopLeft: CGPoint(x: rect.minX, y: rect.maxY),
      angle: mark.angle,
      style: mark.style
    )
    needsDisplay = true
  }

  private func startInlineSession(
    editingID: UUID?,
    originalMark: Annotation?,
    text: String,
    runs: [TextStyleRun]?,
    anchorTopLeft: CGPoint,
    angle: CGFloat,
    style: AnnotationStyle
  ) {
    let overlay = InlineTextOverlayView(frame: .zero)
    let effectiveScale = session.document.scale / max(0.05, scale)
    overlay.setInitialContent(
      text: text, style: style, runs: runs, effectiveScale: effectiveScale)

    overlay.onTextChange = { [weak self] in
      self?.layoutInlineTextOverlay()
    }
    overlay.onSelectionChange = { [weak self] in
      self?.needsDisplay = true
    }
    overlay.onCommit = { [weak self] in
      self?.commitInlineText()
    }
    overlay.onEscape = { [weak self] in
      self?.commitInlineText()
    }
    overlay.onToggleBold = { [weak self] in
      self?.toggleTextTrait(.bold)
    }
    overlay.onToggleItalic = { [weak self] in
      self?.toggleTextTrait(.italic)
    }
    overlay.onStepFontSize = { [weak self] delta in
      self?.adjustStyle(.fontSize, steps: delta, showHUD: false)
    }
    overlay.onDragMove = { [weak self] deltaView in
      self?.moveInlineText(byViewDelta: deltaView)
    }

    inlineText = InlineTextSession(
      editingID: editingID,
      originalMark: originalMark,
      anchorTopLeft: anchorTopLeft,
      angle: angle,
      style: style,
      overlay: overlay
    )
    addSubview(overlay)
    syncInlineTextOverlay()
    if let window {
      if window.isVisible { NSApp.activate(ignoringOtherApps: true) }
      window.makeKeyAndOrderFront(nil)
      window.makeFirstResponder(overlay.textView)
    }
    needsDisplay = true
  }

  func toggleTextTrait(_ trait: TextTrait) {
    if let active = inlineText {
      let updateDefault = active.overlay.toggleTrait(trait)
      if updateDefault {
        if trait == .bold { inlineText?.style.bold.toggle() } else { inlineText?.style.italic.toggle() }
        if let updatedStyle = inlineText?.style {
          palette.save(updatedStyle, for: .text)
        }
      }
      syncInlineTextOverlay()
      needsDisplay = true
      if let window { window.makeFirstResponder(active.overlay.textView) }
      return
    }

    let targetIDs: Set<UUID> =
      !session.selected.isEmpty ? session.selected : (activeEditableMark.map { [$0.id] } ?? [])
    let indices = marks.indices.filter {
      targetIDs.contains(marks[$0].id) && marks[$0].tool == .text
    }
    if !indices.isEmpty {
      let nextValue = !(trait == .bold ? style.bold : style.italic)
      session.checkpoint()
      for idx in indices {
        if trait == .bold {
          marks[idx].style.bold = nextValue
        } else {
          marks[idx].style.italic = nextValue
        }
        if let existingRuns = marks[idx].textRuns, !existingRuns.isEmpty {
          let updatedRuns = existingRuns.map { run in
            var copy = run
            if trait == .bold { copy.bold = nextValue } else { copy.italic = nextValue }
            return copy
          }
          let len = (marks[idx].text as NSString).length
          let normalized = TextStyleRun.normalized(
            updatedRuns, length: len, defaultBold: marks[idx].style.bold,
            defaultItalic: marks[idx].style.italic)
          if normalized.count <= 1 {
            marks[idx].textRuns = nil
            if let only = normalized.first {
              marks[idx].style.bold = only.bold
              marks[idx].style.italic = only.italic
            }
          } else {
            marks[idx].textRuns = normalized
          }
        }
      }
      var saved = palette.load(.text)
      if trait == .bold { saved.bold = nextValue } else { saved.italic = nextValue }
      palette.save(saved, for: .text)
      needsDisplay = true
      return
    }

    updateStyle {
      if trait == .bold { $0.bold.toggle() } else { $0.italic.toggle() }
    }
  }

  func moveInlineText(byViewDelta delta: CGPoint) {
    guard var active = inlineText else { return }
    active.anchorTopLeft.x += delta.x * scale
    active.anchorTopLeft.y += delta.y * scale
    inlineText = active
    layoutInlineTextOverlay()
  }

  func layoutInlineTextOverlay() {
    guard let active = inlineText else { return }
    let anchorView = CGPoint(
      x: active.anchorTopLeft.x / scale + offset.x,
      y: active.anchorTopLeft.y / scale + offset.y)
    let overlayFrame = active.overlay.layoutGeometry(anchorTopLeftView: anchorView)
    if let canvas {
      active.overlay.isHidden = !canvas.viewport.intersects(overlayFrame)
    } else {
      active.overlay.isHidden = false
    }
  }

  func syncInlineTextOverlay() {
    guard let active = inlineText else { return }
    let effectiveScale = session.document.scale / max(0.05, scale)
    active.overlay.apply(style: active.style, effectiveScale: effectiveScale)
    layoutInlineTextOverlay()
  }

  func commitInlineText() {
    guard let active = inlineText else { return }
    closeColorPicker()
    let rawText = active.overlay.currentText
    let isEmpty = rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    let extracted = active.overlay.extractRuns()
    var committedStyle = active.style
    if extracted.runs == nil {
      committedStyle.bold = extracted.uniformBold
      committedStyle.italic = extracted.uniformItalic
    }
    let docScale = session.document.scale
    let size = TextLayout.textSize(
      of: rawText, style: committedStyle, runs: extracted.runs, scale: docScale)
    let originBottomLeft = CGPoint(
      x: active.anchorTopLeft.x, y: active.anchorTopLeft.y - size.height)

    active.overlay.removeFromSuperview()
    inlineText = nil
    session.hiddenID = nil

    if let editingID = active.editingID,
      let idx = marks.firstIndex(where: { $0.id == editingID })
    {
      if isEmpty {
        session.checkpoint()
        marks.remove(at: idx)
        if session.lastCommittedID == editingID { session.lastCommittedID = nil }
      } else {
        var updated = marks[idx]
        updated.points = [originBottomLeft]
        updated.angle = active.angle
        updated.text = rawText
        updated.style = committedStyle
        updated.textRuns = extracted.runs
        if updated != marks[idx] {
          session.checkpoint()
          marks[idx] = updated
        }
        session.lastCommittedID = editingID
      }
    } else if !isEmpty {
      session.draft = Annotation(
        tool: .text,
        points: [originBottomLeft],
        angle: active.angle,
        text: rawText,
        style: committedStyle,
        textRuns: extracted.runs)
      session.commit()
    }

    if let window, window.firstResponder === active.overlay.textView {
      window.makeFirstResponder(self)
    }
    needsDisplay = true
  }

  func cancelInlineText() {
    guard let active = inlineText else { return }
    closeColorPicker()
    active.overlay.removeFromSuperview()
    inlineText = nil
    session.hiddenID = nil
    if let window, window.firstResponder === active.overlay.textView {
      window.makeFirstResponder(self)
    }
    needsDisplay = true
  }
}

import AppKit

final class OutlinedTextLayoutManager: NSLayoutManager {
  var outlineWidth: CGFloat = 0
  var outlineColor: NSColor = .black
  var textShadowEnabled = false
  var shadowOffset: CGSize = .zero
  var shadowBlur: CGFloat = 0

  override func showCGGlyphs(
    _ glyphs: UnsafePointer<CGGlyph>,
    positions: UnsafePointer<CGPoint>,
    count: Int,
    font: NSFont,
    textMatrix: CGAffineTransform,
    attributes: [NSAttributedString.Key: Any] = [:],
    in cgContext: CGContext
  ) {
    cgContext.saveGState()
    defer { cgContext.restoreGState() }

    if textShadowEnabled {
      cgContext.setShadow(
        offset: shadowOffset, blur: shadowBlur,
        color: NSColor.black.withAlphaComponent(0.48).cgColor)
    }

    if outlineWidth > 0 {
      cgContext.setLineJoin(.round)
      cgContext.setLineCap(.round)
      let pct = (2.0 * outlineWidth) / max(1, font.pointSize) * 100.0
      var strokeAttrs = attributes
      strokeAttrs[.strokeWidth] = pct
      strokeAttrs[.strokeColor] = outlineColor
      super.showCGGlyphs(
        glyphs, positions: positions, count: count, font: font,
        textMatrix: textMatrix, attributes: strokeAttrs, in: cgContext)
      if textShadowEnabled {
        cgContext.setShadow(offset: .zero, blur: 0, color: nil)
      }
    }

    super.showCGGlyphs(
      glyphs, positions: positions, count: count, font: font,
      textMatrix: textMatrix, attributes: attributes, in: cgContext)
  }
}

final class InlineTextView: NSTextView {
  var onTextChange: (() -> Void)?
  var onSelectionChange: (() -> Void)?
  var onCommit: (() -> Void)?
  var onEscape: (() -> Void)?
  var onToggleBold: (() -> Void)?
  var onToggleItalic: (() -> Void)?
  var onStepFontSize: ((Int) -> Void)?

  override func didChangeText() {
    super.didChangeText()
    onTextChange?()
  }

  override func setSelectedRanges(
    _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool
  ) {
    super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
    if !stillSelectingFlag {
      onSelectionChange?()
    }
  }

  override func paste(_ sender: Any?) {
    pasteAsPlainText(sender)
  }

  override func keyDown(with event: NSEvent) {
    if hasMarkedText() {
      super.keyDown(with: event)
      return
    }
    let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
    switch Int(event.keyCode) {
    case 53:
      onEscape?()
      return
    case 36, 76:
      if mods == .command {
        onCommit?()
        return
      }
      if mods.isEmpty || mods == .shift {
        insertNewline(nil)
        return
      }
    case 11 where mods == .command:
      onToggleBold?()
      return
    case 34 where mods == .command:
      onToggleItalic?()
      return
    case 24 where mods == .command || mods == [.command, .shift]:
      onStepFontSize?(1)
      return
    case 27 where mods == .command:
      onStepFontSize?(-1)
      return
    default:
      break
    }
    super.keyDown(with: event)
  }
}

final class InlineTextOverlayView: NSView {
  let textView: InlineTextView
  let layoutManager: OutlinedTextLayoutManager
  private(set) var style = AnnotationStyle()
  private var effectiveScale: CGFloat = 1
  private let borderMargin: CGFloat = 8
  private var draggingBorder = false
  private var lastDragPoint = CGPoint.zero
  private var measuredTextWidth: CGFloat = 0

  var onTextChange: (() -> Void)?
  var onSelectionChange: (() -> Void)?
  var onCommit: (() -> Void)?
  var onEscape: (() -> Void)?
  var onToggleBold: (() -> Void)?
  var onToggleItalic: (() -> Void)?
  var onStepFontSize: ((Int) -> Void)?
  var onDragMove: ((CGPoint) -> Void)?

  override var acceptsFirstResponder: Bool { false }

  override init(frame frameRect: NSRect) {
    let storage = NSTextStorage()
    let lm = OutlinedTextLayoutManager()
    storage.addLayoutManager(lm)
    let container = NSTextContainer(
      size: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    container.widthTracksTextView = false
    lm.addTextContainer(container)

    let tv = InlineTextView(frame: .zero, textContainer: container)
    tv.isRichText = true
    tv.importsGraphics = false
    tv.drawsBackground = false
    tv.allowsUndo = true
    tv.usesFontPanel = false
    tv.usesRuler = false
    tv.isAutomaticQuoteSubstitutionEnabled = false
    tv.isAutomaticDashSubstitutionEnabled = false
    tv.isAutomaticSpellingCorrectionEnabled = false
    tv.textContainerInset = .zero
    tv.isHorizontallyResizable = false
    tv.isVerticallyResizable = false
    tv.insertionPointColor = NSColor.white

    self.layoutManager = lm
    self.textView = tv
    super.init(frame: frameRect)
    wantsLayer = true
    addSubview(tv)

    tv.onTextChange = { [weak self] in self?.onTextChange?() }
    tv.onSelectionChange = { [weak self] in self?.onSelectionChange?() }
    tv.onCommit = { [weak self] in self?.onCommit?() }
    tv.onEscape = { [weak self] in self?.onEscape?() }
    tv.onToggleBold = { [weak self] in self?.onToggleBold?() }
    tv.onToggleItalic = { [weak self] in self?.onToggleItalic?() }
    tv.onStepFontSize = { [weak self] delta in self?.onStepFontSize?(delta) }
  }

  required init?(coder: NSCoder) { fatalError() }

  var currentText: String { textView.string }

  private func makeAttributes(bold: Bool, italic: Bool) -> [NSAttributedString.Key: Any] {
    var runStyle = style
    runStyle.bold = bold
    runStyle.italic = italic
    let font = SystemFontCatalog.shared.font(
      for: runStyle, size: style.fontSize * effectiveScale)
    return [
      .font: font,
      .foregroundColor: style.color,
      .paragraphStyle: TextLayout.paragraphStyle(),
      .quanBold: bold,
      .quanItalic: italic,
    ]
  }

  private func applyVisualStyle() {
    textView.insertionPointColor =
      style.background
      ? ((NSColor(rgb: style.backgroundRGB).usingColorSpace(.sRGB)?.brightnessComponent ?? 1) > 0.5
        ? NSColor.black : NSColor.white)
      : style.color
    textView.defaultParagraphStyle = TextLayout.paragraphStyle()

    layoutManager.outlineWidth = style.outline * effectiveScale
    layoutManager.outlineColor = NSColor(rgb: style.outlineRGB)
    layoutManager.textShadowEnabled = !style.background && style.textShadow
    layoutManager.shadowOffset = CGSize(width: 0, height: -1.5 * effectiveScale)
    layoutManager.shadowBlur = max(2.5, style.fontSize * 0.16) * effectiveScale
    if let storage = textView.textStorage, storage.length > 0 {
      layoutManager.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: storage.length))
    }
    textView.alphaValue = style.opacity
    needsDisplay = true
    textView.needsDisplay = true
  }

  func setInitialContent(
    text: String, style: AnnotationStyle, runs: [TextStyleRun]?, effectiveScale: CGFloat
  ) {
    self.style = style
    self.effectiveScale = max(0.05, effectiveScale)
    let attr = TextLayout.attributedString(
      for: text, style: style, runs: runs, scale: self.effectiveScale)
    textView.textStorage?.setAttributedString(attr)
    let len = (text as NSString).length
    if len > 0, let storage = textView.textStorage {
      let endBold = (storage.attribute(.quanBold, at: len - 1, effectiveRange: nil) as? Bool) ?? style.bold
      let endItalic =
        (storage.attribute(.quanItalic, at: len - 1, effectiveRange: nil) as? Bool) ?? style.italic
      textView.typingAttributes = makeAttributes(bold: endBold, italic: endItalic)
    } else {
      textView.typingAttributes = makeAttributes(bold: style.bold, italic: style.italic)
    }
    textView.setSelectedRange(NSRange(location: len, length: 0))
    applyVisualStyle()
  }

  func apply(style: AnnotationStyle, effectiveScale: CGFloat) {
    self.style = style
    self.effectiveScale = max(0.05, effectiveScale)
    let sel = textView.selectedRange()
    let marked = textView.hasMarkedText() ? textView.markedRange() : NSRange(location: NSNotFound, length: 0)
    if let storage = textView.textStorage, storage.length > 0, marked.location == NSNotFound {
      storage.beginEditing()
      let fullRange = NSRange(location: 0, length: storage.length)
      storage.enumerateAttributes(in: fullRange, options: []) { attrs, range, _ in
        let b = (attrs[.quanBold] as? Bool) ?? style.bold
        let it = (attrs[.quanItalic] as? Bool) ?? style.italic
        storage.setAttributes(makeAttributes(bold: b, italic: it), range: range)
      }
      storage.endEditing()
      let clampedLoc = min(sel.location, storage.length)
      let clampedLen = min(sel.length, storage.length - clampedLoc)
      textView.setSelectedRange(NSRange(location: clampedLoc, length: clampedLen))
    }

    let typBold = (textView.typingAttributes[.quanBold] as? Bool) ?? style.bold
    let typItalic = (textView.typingAttributes[.quanItalic] as? Bool) ?? style.italic
    textView.typingAttributes = makeAttributes(bold: typBold, italic: typItalic)
    applyVisualStyle()
  }

  func activeTraits() -> (bold: Bool, italic: Bool) {
    let sel = textView.selectedRange()
    if sel.length > 0, let storage = textView.textStorage, storage.length > 0 {
      let loc = min(sel.location, storage.length)
      let len = min(sel.length, storage.length - loc)
      if len > 0 {
        var allBold = true
        var allItalic = true
        storage.enumerateAttributes(in: NSRange(location: loc, length: len), options: []) {
          attrs, _, _ in
          if ((attrs[.quanBold] as? Bool) ?? style.bold) == false { allBold = false }
          if ((attrs[.quanItalic] as? Bool) ?? style.italic) == false { allItalic = false }
        }
        return (allBold, allItalic)
      }
    }
    let typBold = (textView.typingAttributes[.quanBold] as? Bool) ?? style.bold
    let typItalic = (textView.typingAttributes[.quanItalic] as? Bool) ?? style.italic
    return (typBold, typItalic)
  }

  /// Toggles bold or italic for the current selection or caret typing attributes.
  /// Returns `true` when the editor is empty and the default tool style itself was toggled.
  func toggleTrait(_ trait: TextTrait) -> Bool {
    let sel = textView.selectedRange()
    let totalLen = textView.textStorage?.length ?? 0
    if sel.length > 0, let storage = textView.textStorage, totalLen > 0 {
      let current = activeTraits()
      let newValue = !(trait == .bold ? current.bold : current.italic)
      let loc = min(sel.location, totalLen)
      let len = min(sel.length, totalLen - loc)
      let targetRange = NSRange(location: loc, length: len)
      storage.beginEditing()
      storage.enumerateAttributes(in: targetRange, options: []) { attrs, range, _ in
        let oldB = (attrs[.quanBold] as? Bool) ?? style.bold
        let oldI = (attrs[.quanItalic] as? Bool) ?? style.italic
        let b = trait == .bold ? newValue : oldB
        let it = trait == .italic ? newValue : oldI
        storage.setAttributes(makeAttributes(bold: b, italic: it), range: range)
      }
      storage.endEditing()
      let typB =
        trait == .bold ? newValue : ((textView.typingAttributes[.quanBold] as? Bool) ?? style.bold)
      let typI =
        trait == .italic
        ? newValue : ((textView.typingAttributes[.quanItalic] as? Bool) ?? style.italic)
      textView.typingAttributes = makeAttributes(bold: typB, italic: typI)
      textView.setSelectedRange(targetRange)
      layoutManager.invalidateDisplay(forCharacterRange: targetRange)
      textView.needsDisplay = true
      return false
    }

    if totalLen == 0 {
      if trait == .bold { style.bold.toggle() } else { style.italic.toggle() }
      textView.typingAttributes = makeAttributes(bold: style.bold, italic: style.italic)
      return true
    }

    let typB = (textView.typingAttributes[.quanBold] as? Bool) ?? style.bold
    let typI = (textView.typingAttributes[.quanItalic] as? Bool) ?? style.italic
    let nextB = trait == .bold ? !typB : typB
    let nextI = trait == .italic ? !typI : typI
    textView.typingAttributes = makeAttributes(bold: nextB, italic: nextI)
    return false
  }

  func extractRuns() -> (runs: [TextStyleRun]?, uniformBold: Bool, uniformItalic: Bool) {
    guard let storage = textView.textStorage, storage.length > 0 else {
      return (nil, style.bold, style.italic)
    }
    var rawRuns = [TextStyleRun]()
    let fullRange = NSRange(location: 0, length: storage.length)
    storage.enumerateAttributes(in: fullRange, options: []) { attrs, range, _ in
      let b = (attrs[.quanBold] as? Bool) ?? style.bold
      let it = (attrs[.quanItalic] as? Bool) ?? style.italic
      rawRuns.append(
        TextStyleRun(location: range.location, length: range.length, bold: b, italic: it))
    }
    let normalized = TextStyleRun.normalized(
      rawRuns, length: storage.length, defaultBold: style.bold, defaultItalic: style.italic)
    if normalized.count == 1 {
      return (nil, normalized[0].bold, normalized[0].italic)
    }
    return (normalized, style.bold, style.italic)
  }

  func layoutGeometry(anchorTopLeftView: CGPoint) -> CGRect {
    let extracted = extractRuns()
    let measured = TextLayout.textSize(
      of: textView.string, style: style, runs: extracted.runs, scale: effectiveScale)
    measuredTextWidth = measured.width
    let minWidth = max(28, ceil(style.fontSize * effectiveScale * 1.4))
    let boxHeight =
      textView.string.isEmpty
      ? TextLayout.singleLineHeight(for: style, scale: effectiveScale)
      : max(1, ceil(measured.height))
    let boxSize = CGSize(
      width: max(minWidth, ceil(measured.width) + 6),
      height: boxHeight)
    let pad =
      style.background
      ? TextLayout.backgroundInsets(for: style, scale: effectiveScale)
      : (x: CGFloat(0), y: CGFloat(0), radius: CGFloat(0))
    let insetX = borderMargin + pad.x
    let insetY = borderMargin + pad.y
    let overlayFrame = CGRect(
      x: anchorTopLeftView.x - insetX,
      y: anchorTopLeftView.y - boxSize.height - insetY,
      width: boxSize.width + insetX * 2,
      height: boxSize.height + insetY * 2
    )
    frame = overlayFrame
    textView.frame = CGRect(x: insetX, y: insetY, width: boxSize.width, height: boxSize.height)
    window?.invalidateCursorRects(for: self)
    needsDisplay = true
    return overlayFrame
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .openHand)
    addCursorRect(textView.frame, cursor: .iBeam)
  }

  override func draw(_ dirtyRect: NSRect) {
    let pad =
      style.background
      ? TextLayout.backgroundInsets(for: style, scale: effectiveScale)
      : (x: CGFloat(0), y: CGFloat(0), radius: CGFloat(0))
    let contentRect = bounds.insetBy(dx: borderMargin, dy: borderMargin)

    if style.background {
      let pillWidth =
        textView.string.isEmpty ? contentRect.width : measuredTextWidth + pad.x * 2
      let pillRect = CGRect(
        x: contentRect.minX, y: contentRect.minY, width: pillWidth, height: contentRect.height)
      let c = NSGraphicsContext.current?.cgContext
      c?.saveGState()
      if style.textShadow {
        c?.setShadow(
          offset: CGSize(width: 0, height: -2 * effectiveScale),
          blur: 6 * effectiveScale,
          color: NSColor.black.withAlphaComponent(0.28 * style.opacity).cgColor)
      }
      NSColor(rgb: style.backgroundRGB).withAlphaComponent(style.opacity).setFill()
      NSBezierPath(roundedRect: pillRect, xRadius: pad.radius, yRadius: pad.radius).fill()
      c?.restoreGState()
    }

    let frameRect = contentRect.insetBy(dx: -3, dy: -3)
    let halo = NSBezierPath(roundedRect: frameRect, xRadius: 4, yRadius: 4)
    halo.lineWidth = 2.0
    NSColor.black.withAlphaComponent(0.32).setStroke()
    halo.stroke()

    let dash = NSBezierPath(roundedRect: frameRect, xRadius: 4, yRadius: 4)
    dash.lineWidth = 1.25
    dash.setLineDash([4, 3], count: 2, phase: 0)
    NSColor.white.withAlphaComponent(0.95).setStroke()
    dash.stroke()
  }

  override func mouseDown(with event: NSEvent) {
    let local = convert(event.locationInWindow, from: nil)
    if textView.frame.contains(local) {
      window?.makeFirstResponder(textView)
      textView.mouseDown(with: event)
      return
    }
    draggingBorder = true
    lastDragPoint = event.locationInWindow
    NSCursor.closedHand.push()
  }

  override func mouseDragged(with event: NSEvent) {
    guard draggingBorder else {
      super.mouseDragged(with: event)
      return
    }
    let current = event.locationInWindow
    let delta = CGPoint(x: current.x - lastDragPoint.x, y: current.y - lastDragPoint.y)
    lastDragPoint = current
    onDragMove?(delta)
  }

  override func mouseUp(with event: NSEvent) {
    if draggingBorder {
      draggingBorder = false
      NSCursor.pop()
      window?.makeFirstResponder(textView)
      return
    }
    super.mouseUp(with: event)
  }
}

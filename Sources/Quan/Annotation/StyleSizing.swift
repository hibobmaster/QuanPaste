import AppKit

struct ScrollStepAccumulator {
  var accumulated: CGFloat = 0

  mutating func steps(
    deltaY: CGFloat, precise: Bool, phase: NSEvent.Phase, momentum: NSEvent.Phase,
    threshold: CGFloat
  ) -> Int {
    guard momentum.isEmpty else {
      accumulated = 0
      return 0
    }
    guard precise else {
      accumulated = 0
      return deltaY == 0 ? 0 : (deltaY > 0 ? 1 : -1)
    }
    if phase == .began { accumulated = 0 }
    accumulated += deltaY
    let stepThreshold = max(1, threshold)
    let count = Int(accumulated / stepThreshold)
    if count != 0 { accumulated -= CGFloat(count) * stepThreshold }
    if phase == .ended || phase == .cancelled { accumulated = 0 }
    return count
  }
}

enum StyleSizeTarget: Equatable {
  case width, fontSize, strength, magnification, radius, opacity

  var threshold: CGFloat {
    switch self {
    case .width: return 10
    case .magnification: return 20
    default: return 12
    }
  }

  func apply(steps: Int, to style: inout AnnotationStyle) -> Bool {
    guard steps != 0 else { return false }
    let original = style
    let direction: CGFloat = steps > 0 ? 1 : -1
    let count = abs(steps)
    switch self {
    case .width:
      style.width = min(64, max(1, (style.width + CGFloat(steps)).rounded()))
    case .fontSize:
      for _ in 0..<count {
        let current = style.fontSize.rounded()
        let delta: CGFloat
        if steps > 0 {
          delta = current < 20 ? 1 : (current < 48 ? 2 : 4)
        } else {
          delta = current <= 20 ? 1 : (current <= 48 ? 2 : 4)
        }
        style.fontSize = min(128, max(8, current + direction * delta))
      }
    case .strength:
      style.strength = min(64, max(2, style.strength + CGFloat(steps) * 2))
    case .magnification:
      style.magnification = min(8, max(2, (style.magnification + CGFloat(steps)).rounded()))
    case .radius:
      style.radius = min(64, max(0, style.radius + CGFloat(steps) * 2))
    case .opacity:
      let stepped = ((style.opacity * 20).rounded() + CGFloat(steps)) / 20
      style.opacity = min(1, max(0.05, stepped))
    }
    return style != original
  }

  func badgeText(for style: AnnotationStyle) -> String {
    switch self {
    case .width:
      return tr("style.width") + " \(Int(style.width.rounded()))"
    case .fontSize:
      return tr("style.size") + " \(Int(style.fontSize.rounded()))"
    case .strength:
      return tr("style.strength") + " \(Int(style.strength.rounded()))"
    case .magnification:
      return tr("style.zoom") + " \(Int(style.magnification.rounded()))×"
    case .radius:
      return tr("output.radius") + " \(Int(style.radius.rounded()))"
    case .opacity:
      return tr("style.opacity") + " \(Int((style.opacity * 100).rounded()))%"
    }
  }
}


extension Editor {
  var primaryScrollTarget: StyleSizeTarget? {
    let tool = styleTool
    guard barVisible, tool != .move, tool != .redact, tool != .eraser else { return nil }
    let current = style
    switch tool {
    case .loupe:
      return .magnification
    case .mosaic, .blur:
      return .strength
    case .text, .number:
      return .fontSize
    case .rounded where current.filled:
      return .radius
    default:
      if !(tool.shape && current.filled) && current.region(for: tool) == .standard {
        return .width
      }
      return nil
    }
  }
  func adjustStyle(_ target: StyleSizeTarget, steps: Int, showHUD: Bool = true) {
    guard steps != 0 else { return }
    var preview = style
    if target.apply(steps: steps, to: &preview) {
      updateStyle { _ = target.apply(steps: steps, to: &$0) }
    }
    if showHUD {
      let current = style
      let preview: (width: CGFloat, rgb: Int)? =
        target == .width ? (current.width, current.rgb) : nil
      presentSizeHint(target.badgeText(for: current), preview: preview)
    }
  }
  func presentSizeHint(_ text: String, preview: (width: CGFloat, rgb: Int)? = nil) {
    sizeHint = text
    sizeHintPreview = preview
    sizeHintTask?.cancel()
    let task = DispatchWorkItem { [weak self] in
      self?.sizeHint = nil
      self?.sizeHintPreview = nil
      self?.needsDisplay = true
    }
    sizeHintTask = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: task)
    needsDisplay = true
  }
  func clearSizeHint() {
    sizeHintTask?.cancel()
    sizeHintTask = nil
    if sizeHint != nil || sizeHintPreview != nil {
      sizeHint = nil
      sizeHintPreview = nil
      needsDisplay = true
    }
  }
  func drawSizeHint() {
    guard let sizeHint, barVisible else { return }
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 12, weight: .medium),
      .foregroundColor: NSColor.white,
    ]
    let textSize = sizeHint.size(withAttributes: attrs)
    let dotSlot: CGFloat = sizeHintPreview == nil ? 0 : 22
    let width = ceil(textSize.width) + 18 + dotSlot
    let height: CGFloat = 26
    let cx = pointerInside ? cursor.x / scale : bar.midX
    let cy = pointerInside ? cursor.y / scale : bar.maxY
    var y = cy + 18
    if y + height > bounds.height - 4 { y = max(4, cy - height - 18) }
    let rect = CGRect(
      x: max(4, min(bounds.width - width - 4, cx - width / 2)),
      y: max(4, min(bounds.height - height - 4, y)),
      width: width, height: height)
    let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
    NSColor(white: 0.08, alpha: 0.94).setFill()
    path.fill()
    NSColor.white.withAlphaComponent(0.14).setStroke()
    path.lineWidth = 0.5
    path.stroke()
    if let preview = sizeHintPreview {
      let diameter = min(16, max(2, preview.width))
      let dotRect = CGRect(
        x: rect.minX + 9 + (16 - diameter) / 2,
        y: rect.midY - diameter / 2,
        width: diameter, height: diameter)
      NSColor(rgb: preview.rgb).setFill()
      NSBezierPath(ovalIn: dotRect).fill()
      NSColor.white.withAlphaComponent(0.55).setStroke()
      let ring = NSBezierPath(ovalIn: dotRect)
      ring.lineWidth = 0.75
      ring.stroke()
    }
    sizeHint.draw(
      at: CGPoint(x: rect.minX + 9 + dotSlot, y: rect.minY + (height - textSize.height) / 2),
      withAttributes: attrs)
  }
  func chooseTip(_ index: Int, delta: CGFloat = 0) {
    if index < 0 {
      updateStyle { $0.width = min(64, max(1, $0.width + delta)) }
      return
    }
    var tips = palette.tips(styleTool)
    guard tips.widths.indices.contains(index) else { return }
    tips.active = index
    tips.widths[index] = min(64, max(1, tips.widths[index] + delta))
    palette.saveTips(tips, for: styleTool)
    updateStyle { $0.width = tips.widths[index] }
  }
  func widthCells(current: AnnotationStyle) -> [StyleCell] {
    let currentWidth = Int(current.width.rounded())
    return [
      StyleCell(
        title: tr("style.width") + " \(currentWidth) ▾",
        tip: -1,
        scrollTarget: .width
      ) { [weak self] menu in
        for n in [1, 2, 3, 4, 5, 6, 8, 10, 12, 16, 24, 32] {
          menu.addItem(
            MenuCommand("\(n)", checked: n == currentWidth) {
              self?.updateStyle { $0.width = CGFloat(n) }
            })
        }
      }
    ]
  }
}

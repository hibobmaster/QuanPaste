package import AppKit

extension CGRect {
  package var center: CGPoint { CGPoint(x: midX, y: midY) }
}
extension CGPoint {
  func distance(_ p: CGPoint) -> CGFloat { hypot(p.x - x, p.y - y) }
  func rotated(_ angle: CGFloat, around p: CGPoint) -> CGPoint {
    CGPoint(
      x: p.x + (x - p.x) * cos(angle) - (y - p.y) * sin(angle),
      y: p.y + (x - p.x) * sin(angle) + (y - p.y) * cos(angle))
  }
}

extension Annotation {
  var canRotate: Bool { tool != .eraser && tool != .move }
  var maskRect: CGRect { angle == 0 ? box.integral : box.integral.insetBy(dx: -1, dy: -1) }
  func renderBounds(_ scale: CGFloat) -> CGRect {
    (tool == .redact ? maskRect : bounds(scale)).applying(rotation(scale)).integral
  }
  func rotation(_ scale: CGFloat) -> CGAffineTransform {
    guard canRotate, angle != 0 else { return .identity }
    let c = bounds(scale).center
    return CGAffineTransform(translationX: c.x, y: c.y).rotated(by: angle).translatedBy(
      x: -c.x, y: -c.y)
  }
  func visualBox(_ scale: CGFloat) -> CGRect {
    let base = (tool == .arrow ? path(scale).boundingBoxOfPath : bounds(scale)).applying(
      rotation(scale))
    let margin = max(3, tool == .text ? style.outline + (style.textShadow ? 4 : 0) : 3) * scale
    return base.insetBy(dx: -margin, dy: -margin)
  }
}
struct SelectionGesture {
  enum Kind { case move, resize, rotate }
  let kind: Kind
  let original: [Annotation]
  let ids: Set<UUID>
  let rect: CGRect
  let anchor: CGPoint
  let scale: CGFloat
  func apply(to p: CGPoint) -> [Annotation] {
    let pivot = rect.center
    let theta = atan2(p.y - pivot.y, p.x - pivot.x) - atan2(anchor.y - pivot.y, anchor.x - pivot.x)
    let factor = min(30, max(0.05, p.distance(pivot) / max(1, anchor.distance(pivot))))
    return original.map { source in
      guard ids.contains(source.id) else { return source }
      var result = source
      switch kind {
      case .move:
        result.points = source.points.map {
          CGPoint(x: $0.x + p.x - anchor.x, y: $0.y + p.y - anchor.y)
        }
      case .resize:
        if source.tool == .redact, source.angle == 0, ids.count == 1 {
          var lo = source.box.origin
          var hi = CGPoint(x: source.box.maxX, y: source.box.maxY)
          if anchor.x < rect.midX - rect.width / 4 { lo.x = min(hi.x - 1, lo.x + p.x - anchor.x) }
          if anchor.x > rect.midX + rect.width / 4 { hi.x = max(lo.x + 1, hi.x + p.x - anchor.x) }
          if anchor.y < rect.midY - rect.height / 4 { lo.y = min(hi.y - 1, lo.y + p.y - anchor.y) }
          if anchor.y > rect.midY + rect.height / 4 { hi.y = max(lo.y + 1, hi.y + p.y - anchor.y) }
          result.points = [lo, hi]
          break
        }
        result.points = source.points.map {
          CGPoint(x: pivot.x + ($0.x - pivot.x) * factor, y: pivot.y + ($0.y - pivot.y) * factor)
        }
        result.cutouts = source.cutouts?.map {
          Cutout(
            rect: $0.rect.applying(CGAffineTransform(scaleX: factor, y: factor)),
            ellipse: $0.ellipse, angle: $0.angle)
        }
        if source.tool == .text || source.tool == .number {
          result.style.fontSize = min(512, max(4, source.style.fontSize * factor))
        }
      case .rotate:
        let oldCenter = source.bounds(scale).center
        let newCenter = oldCenter.rotated(theta, around: pivot)
        result.points = source.points.map {
          CGPoint(x: $0.x + newCenter.x - oldCenter.x, y: $0.y + newCenter.y - oldCenter.y)
        }
        result.angle += theta
      }
      return result
    }
  }
}

extension Editor {
  var selectedMarks: [Annotation] { marks.filter { session.selected.contains($0.id) } }
  var handles: CGRect {
    selectedMarks.reduce(CGRect.null) { $0.union($1.visualBox(session.document.scale)) }
  }
  func corners(_ rect: CGRect) -> [CGPoint] {
    [
      rect.origin, CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.minX, y: rect.maxY),
      CGPoint(x: rect.maxX, y: rect.maxY),
    ]
  }
  func resizingHandles(_ rect: CGRect) -> [CGPoint] {
    var result = corners(rect)
    if selectedMarks.count == 1 && selectedMarks[0].tool == .redact && selectedMarks[0].angle == 0 {
      result += [
        CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.midX, y: rect.maxY),
        CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.maxX, y: rect.midY),
      ]
    }
    return result
  }
  func rotationHandle(_ rect: CGRect) -> CGPoint {
    CGPoint(x: rect.midX, y: rect.maxY + 20 * scale)
  }
  func drawHandles(_ c: CGContext) {
    guard !session.selected.isEmpty else { return }
    let box = handles
    guard !box.isNull else { return }
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: offset.x, y: offset.y)
    c.scaleBy(x: 1 / scale, y: 1 / scale)
    c.setStrokeColor(NSColor.systemBlue.cgColor)
    c.setLineWidth(scale)
    c.stroke(box)
    var points = resizingHandles(box)
    if selectedMarks.allSatisfy(\.canRotate) {
      let handle = rotationHandle(box)
      c.move(to: CGPoint(x: box.midX, y: box.maxY))
      c.addLine(to: handle)
      c.strokePath()
      points.append(handle)
    }
    for p in points {
      let circle = CGRect(origin: p, size: .zero).insetBy(dx: -4 * scale, dy: -4 * scale)
      c.setFillColor(NSColor.white.cgColor)
      c.fillEllipse(in: circle)
      c.strokeEllipse(in: circle)
    }
  }
  func selectMark(at p: CGPoint, extending: Bool, doubleClick: Bool) -> Bool {
    let box = handles
    var kind = SelectionGesture.Kind.move
    if !box.isNull, resizingHandles(box).contains(where: { $0.distance(p) < 7 * scale }) {
      kind = .resize
    } else if !box.isNull, selectedMarks.allSatisfy(\.canRotate),
      rotationHandle(box).distance(p) < 8 * scale
    {
      kind = .rotate
    } else if let i = marks.lastIndex(where: { $0.hit(p, scale: session.document.scale) }) {
      let id = marks[i].id
      if extending {
        if !session.selected.insert(id).inserted { session.selected.remove(id) }
        needsDisplay = true
        return true
      }
      if !session.selected.contains(id) { session.selected = [id] }
      if doubleClick && marks[i].tool == .text {
        session.selected = []
        beginInlineText(editing: marks[i])
        return true
      }
      if doubleClick && marks[i].tool == .number {
        if let value = askText(tr("selection.edit_text"), marks[i].text), !value.isEmpty {
          session.checkpoint()
          marks[i].text = value
        }
        needsDisplay = true
        return true
      }
    } else {
      session.selected = []
      needsDisplay = true
      return false
    }
    moving = SelectionGesture(
      kind: kind, original: marks, ids: session.selected, rect: handles, anchor: p,
      scale: session.document.scale)
    needsDisplay = true
    return true
  }
  func deleteSelection() {
    var ids = session.selected
    if ids.isEmpty, let item = marks.last(where: { $0.hit(cursor, scale: session.document.scale) })
    {
      ids.insert(item.id)
    }
    guard !ids.isEmpty else { return }
    let removingMask = marks.contains { ids.contains($0.id) && $0.tool == .redact }
    session.checkpoint()
    marks.removeAll { ids.contains($0.id) }
    session.selected = []
    if let id = session.lastCommittedID, ids.contains(id) { session.lastCommittedID = nil }
    if removingMask { maskInfo = reviewLabel() }
  }
}

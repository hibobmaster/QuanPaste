import AppKit

struct Lasso {
  var points: [CGPoint]
  var extending: Bool
  var outline: CGPath {
    let path = CGMutablePath()
    path.addLines(between: points)
    path.closeSubpath()
    return path
  }
  func select(_ marks: [Annotation], scale: CGFloat) -> Set<UUID> {
    guard points.count >= 3 else { return [] }
    let area = outline
    let box = area.boundingBoxOfPath
    return Set(
      marks.compactMap { mark in
        guard
          box.intersects(
            mark.visualBox(scale).insetBy(
              dx: -scale * mark.style.width, dy: -scale * mark.style.width))
        else { return nil }
        var transform = mark.rotation(scale).inverted()
        guard let local = area.copy(using: &transform) else { return nil }
        let tool = mark.tool
        var ink = mark.path(scale)
        if tool != .text && tool != .number && tool != .redact && !tool.filtered
          && mark.region == .standard && !(tool.shape && mark.style.filled)
        {
          ink = ink.copy(
            strokingWithWidth: mark.style.width * scale, lineCap: .round, lineJoin: .round,
            miterLimit: 1)
          if mark.solidHead { ink = ink.union(mark.heads(scale)) }
        }
        for cut in mark.cutouts ?? [] { ink = ink.subtracting(cut.path(from: mark.first)) }
        return ink.intersects(local) ? mark.id : nil
      })
  }
}

extension Editor {
  func finishLasso() {
    guard let lasso else { return }
    let ids = lasso.select(marks, scale: session.document.scale)
    session.selected = lasso.extending ? session.selected.union(ids) : ids
    self.lasso = nil
    needsDisplay = true
  }

  func drawLasso(_ c: CGContext) {
    guard let lasso, lasso.points.count > 1 else { return }
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: offset.x, y: offset.y)
    c.scaleBy(x: 1 / scale, y: 1 / scale)
    c.setStrokeColor(NSColor.systemBlue.cgColor)
    c.setFillColor(NSColor.systemBlue.withAlphaComponent(0.16).cgColor)
    c.setLineWidth(1.5 * scale)
    c.setLineDash(phase: 0, lengths: [4 * scale, 3 * scale])
    c.addPath(lasso.outline)
    c.drawPath(using: .fillStroke)
  }
}

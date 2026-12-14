import AppKit
import CoreImage

enum AnnotationTool: String, Codable, CaseIterable {
  case move, rectangle, ellipse, arrow, line, brush, text, mosaic, blur, redact
  var filtered: Bool { self == .mosaic || self == .blur }
}
struct Annotation: Identifiable, Equatable, Codable {
  var id = UUID()
  var tool: AnnotationTool
  var points: [CGPoint]
  var text = ""
  var style = AnnotationStyle()
  var box: CGRect {
    let a = points.first ?? .zero
    let b = points.last ?? a
    return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
  }
  func paint(_ c: CGContext, _ scale: CGFloat, filters: @autoclosure () -> CIContext) {
    let a = points.first ?? .zero
    let b = points.last ?? a
    guard !points.isEmpty else { return }
    c.saveGState()
    defer { c.restoreGState() }
    let r = box
    let ink = style.color
    c.setStrokeColor(ink.cgColor)
    c.setFillColor(ink.cgColor)
    if tool != .redact && !tool.filtered { c.setAlpha(style.opacity) }
    c.setLineWidth(style.width * scale)
    c.setLineCap(.round)
    switch tool {
    case .rectangle: if style.filled { c.fill(r) } else { c.stroke(r) }
    case .ellipse: if style.filled { c.fillEllipse(in: r) } else { c.strokeEllipse(in: r) }
    case .arrow, .line, .brush:
      c.addLines(between: tool == .brush ? points : [a, b])
      if tool == .arrow {
        let t = atan2(b.y - a.y, b.x - a.x)
        for v in [t - 0.48, t + 0.48] {
          c.move(to: b)
          c.addLine(to: CGPoint(x: b.x - 14 * scale * cos(v), y: b.y - 14 * scale * sin(v)))
        }
      }
      c.strokePath()
    case .text:
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
      text.draw(
        at: a,
        withAttributes: [
          .font: NSFont.boldSystemFont(ofSize: 20 * scale), .foregroundColor: ink,
        ])
      NSGraphicsContext.restoreGraphicsState()
    case .mosaic, .blur:
      guard !r.isEmpty,
        let src = c.makeImage()?.cropping(
          to: CGRect(x: r.minX, y: CGFloat(c.height) - r.maxY, width: r.width, height: r.height))
      else { return }
      let im = CIImage(cgImage: src)
      let out = im.clampedToExtent().applyingFilter(
        tool == .mosaic ? "CIPixellate" : "CIGaussianBlur",
        parameters: [tool == .mosaic ? kCIInputScaleKey : kCIInputRadiusKey: style.strength * scale]
      )
      if let part = filters().createCGImage(out, from: im.extent) { c.draw(part, in: r) }
    case .move: break
    case .redact:
      c.setFillColor(NSColor.black.cgColor)
      c.fill(r)
    }
  }
}

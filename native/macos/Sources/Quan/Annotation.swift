import AppKit
import CoreImage

enum AnnotationTool: String, Codable, CaseIterable {
  case move, rectangle, ellipse, arrow, line, brush, text, mosaic, blur, redact
  case highlighter, eraser, number, polyline, rounded, loupe
  var filtered: Bool { self == .mosaic || self == .blur || self == .loupe }
  var freehand: Bool { self == .brush || self == .highlighter }
  var shape: Bool { self == .rectangle || self == .ellipse || self == .rounded }
}

struct Annotation: Identifiable, Equatable, Codable {
  var id = UUID()
  var tool: AnnotationTool
  var points: [CGPoint]
  var angle: CGFloat = 0
  var text = ""
  var style = AnnotationStyle()
  var first: CGPoint { points.first ?? .zero }
  var last: CGPoint { points.last ?? first }
  var box: CGRect {
    if tool.freehand || tool == .polyline { return path(1).boundingBoxOfPath }
    return CGRect(
      x: min(first.x, last.x), y: min(first.y, last.y), width: abs(first.x - last.x),
      height: abs(first.y - last.y))
  }

  func textAttributes(_ scale: CGFloat) -> [NSAttributedString.Key: Any] {
    let size = style.fontSize * scale
    let font = NSFont(name: style.fontName, size: size) ?? NSFont.boldSystemFont(ofSize: size)
    var result: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: style.color]
    if style.background { result[.backgroundColor] = NSColor(rgb: style.backgroundRGB) }
    if style.outline > 0 {
      result[.strokeWidth] = -style.outline
      result[.strokeColor] = NSColor(rgb: style.outlineRGB)
    }
    return result
  }
  func bounds(_ scale: CGFloat) -> CGRect {
    switch tool {
    case .number:
      let diameter = max(
        1.5 * style.fontSize * scale,
        text.size(withAttributes: textAttributes(scale)).width + 10 * scale)
      return CGRect(
        x: first.x - diameter / 2, y: first.y - diameter / 2, width: diameter, height: diameter)
    case .text: return CGRect(origin: first, size: text.size(withAttributes: textAttributes(scale)))
    default: return box
    }
  }
  func path(_ scale: CGFloat) -> CGPath {
    let path = CGMutablePath()
    switch tool {
    case .brush, .highlighter, .polyline:
      if !points.isEmpty {
        path.addLines(between: points)
        if points.count == 1 { path.addLine(to: CGPoint(x: first.x + 0.01, y: first.y)) }
      }
    case .line, .arrow:
      path.addLines(between: [first, last])
      if tool == .arrow {
        func head(_ from: CGPoint, _ end: CGPoint) {
          let t = atan2(end.y - from.y, end.x - from.x)
          let length = max(10, style.width * 3 + 5) * scale
          for v in [t - 0.48, t + 0.48] {
            path.move(to: end)
            path.addLine(to: CGPoint(x: end.x - length * cos(v), y: end.y - length * sin(v)))
          }
        }
        if style.arrow != .reverse { head(first, last) }
        if style.arrow != .forward { head(last, first) }
      }
    case .ellipse, .loupe: path.addEllipse(in: box)
    case .rounded:
      let radius = min(style.radius * scale, min(box.width, box.height) / 2)
      path.addRoundedRect(in: box, cornerWidth: radius, cornerHeight: radius)
    default: path.addRect(bounds(scale))
    }
    return path
  }
  func hit(_ point: CGPoint, scale: CGFloat) -> Bool {
    let point = point.applying(rotation(scale).inverted())
    let outline = path(scale)
    if tool == .text || tool == .number || tool == .redact || tool.filtered
      || (tool.shape && style.filled)
    {
      if outline.contains(point) { return true }
    }
    return outline.copy(
      strokingWithWidth: (style.width + 8) * scale, lineCap: .round, lineJoin: .round, miterLimit: 1
    ).contains(point)
  }
  func paint(
    _ c: CGContext, _ scale: CGFloat, origin: CGPoint = .zero, filters: @autoclosure () -> CIContext
  ) {
    guard !points.isEmpty else { return }
    c.saveGState()
    defer { c.restoreGState() }
    c.concatenate(rotation(scale))
    let r = bounds(scale)
    let ink = style.color
    c.setStrokeColor(ink.cgColor)
    c.setFillColor(ink.cgColor)
    if tool != .redact && !tool.filtered { c.setAlpha(style.opacity) }
    let width = style.width * scale
    c.setLineWidth(width)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    switch style.dash {
    case .solid: break
    case .dashed: c.setLineDash(phase: 0, lengths: [width * 3, width * 2])
    case .dotted: c.setLineDash(phase: 0, lengths: [0.1, width * 2])
    }
    switch tool {
    case .rectangle, .ellipse, .rounded, .arrow, .line, .brush, .polyline, .highlighter:
      c.addPath(path(scale))
      if tool.shape && style.filled { c.fillPath() } else { c.strokePath() }
    case .text, .number:
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
      var attrs = textAttributes(scale)
      var origin = first
      if tool == .number {
        if style.square { c.fill(r) } else { c.fillEllipse(in: r) }
        let fg = ink.usingColorSpace(.sRGB) ?? ink
        let luminance =
          fg.redComponent * 0.299 + fg.greenComponent * 0.587 + fg.blueComponent * 0.114
        attrs[.foregroundColor] = luminance > 0.62 ? NSColor.black : NSColor.white
        let size = text.size(withAttributes: attrs)
        origin = CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2)
      }
      text.draw(at: origin, withAttributes: attrs)
      NSGraphicsContext.restoreGraphicsState()
    case .mosaic, .blur, .loupe:
      guard !r.isEmpty, let image = c.makeImage() else { return }
      let work = CGRect(origin: origin, size: image.pixelBounds.size)
      let clipped = r.integral.intersection(work)
      guard !clipped.isEmpty,
        let src = image.cropping(
          to: CGRect(
            x: clipped.minX - work.minX, y: work.maxY - clipped.maxY, width: clipped.width,
            height: clipped.height))
      else { return }
      if tool == .loupe {
        c.saveGState()
        c.addEllipse(in: r)
        c.clip()
        let factor = style.magnification
        c.translateBy(x: r.midX, y: r.midY)
        c.scaleBy(x: factor, y: factor)
        c.translateBy(x: -r.midX, y: -r.midY)
        c.draw(src, in: clipped)
        c.restoreGState()
        c.strokeEllipse(in: r)
        return
      }
      let im = CIImage(cgImage: src)
      let out = im.clampedToExtent().applyingFilter(
        tool == .mosaic ? "CIPixellate" : "CIGaussianBlur",
        parameters: [tool == .mosaic ? kCIInputScaleKey : kCIInputRadiusKey: style.strength * scale]
      )
      if let part = filters().createCGImage(out, from: im.extent) { c.draw(part, in: clipped) }
    case .move, .eraser: break
    case .redact:
      c.setFillColor(NSColor.black.cgColor)
      c.fill(r.integral)
    }
  }
}

package import AppKit
import CoreImage

package enum AnnotationTool: String, Codable, CaseIterable {
  case move, rectangle, ellipse, arrow, line, brush, text, mosaic, blur, redact
  case highlighter, eraser, number, polyline, rounded, loupe
  var filtered: Bool { self == .mosaic || self == .blur || self == .loupe }
  var freehand: Bool { self == .brush || self == .highlighter }
  var shape: Bool { self == .rectangle || self == .ellipse || self == .rounded }
}

package struct TextStyleRun: Codable, Equatable {
  var location: Int
  var length: Int
  var bold: Bool
  var italic: Bool

  static func normalized(
    _ runs: [TextStyleRun]?,
    length: Int,
    defaultBold: Bool,
    defaultItalic: Bool
  ) -> [TextStyleRun] {
    guard length > 0 else { return [] }
    guard let runs, !runs.isEmpty else {
      return [TextStyleRun(location: 0, length: length, bold: defaultBold, italic: defaultItalic)]
    }
    var boldFlags = Array(repeating: defaultBold, count: length)
    var italicFlags = Array(repeating: defaultItalic, count: length)
    for run in runs {
      let start = max(0, run.location)
      let end = min(length, run.location + run.length)
      guard start < end else { continue }
      for i in start..<end {
        boldFlags[i] = run.bold
        italicFlags[i] = run.italic
      }
    }
    var merged = [TextStyleRun]()
    var curStart = 0
    for i in 1...length {
      let changed =
        i == length || boldFlags[i] != boldFlags[curStart] || italicFlags[i] != italicFlags[curStart]
      if changed {
        merged.append(
          TextStyleRun(
            location: curStart,
            length: i - curStart,
            bold: boldFlags[curStart],
            italic: italicFlags[curStart]))
        curStart = i
      }
    }
    return merged
  }
}

package struct Annotation: Identifiable, Equatable, Codable {
  package var id = UUID()
  package var tool: AnnotationTool
  package var points: [CGPoint]
  package var angle: CGFloat = 0
  package var text = ""
  package var style = AnnotationStyle()
  package var textRuns: [TextStyleRun]?
  package var cutouts: [Cutout]?
  package init(
    id: UUID = UUID(), tool: AnnotationTool, points: [CGPoint], angle: CGFloat = 0,
    text: String = "", style: AnnotationStyle = AnnotationStyle(),
    textRuns: [TextStyleRun]? = nil, cutouts: [Cutout]? = nil
  ) {
    self.id = id
    self.tool = tool
    self.points = points
    self.angle = angle
    self.text = text
    self.style = style
    self.textRuns = textRuns
    self.cutouts = cutouts
  }
  var first: CGPoint { points.first ?? .zero }
  var last: CGPoint { points.last ?? first }
  var box: CGRect {
    if stroke || tool == .polyline { return path(1).boundingBoxOfPath }
    if region == .circle {
      let d = min(abs(last.x - first.x), abs(last.y - first.y))
      return CGRect(
        x: last.x < first.x ? first.x - d : first.x, y: last.y < first.y ? first.y - d : first.y,
        width: d, height: d)
    }
    return CGRect(
      x: min(first.x, last.x), y: min(first.y, last.y), width: abs(first.x - last.x),
      height: abs(first.y - last.y))
  }

  func textAttributes(_ scale: CGFloat) -> [NSAttributedString.Key: Any] {
    let size = style.fontSize * scale
    let font = SystemFontCatalog.shared.font(for: style, size: size, isNumber: tool == .number)
    return [.font: font, .foregroundColor: style.color]
  }
  func bounds(_ scale: CGFloat) -> CGRect {
    switch tool {
    case .number:
      let diameter = max(
        1.5 * style.fontSize * scale,
        text.size(withAttributes: textAttributes(scale)).width + 10 * scale)
      return CGRect(
        x: first.x - diameter / 2, y: first.y - diameter / 2, width: diameter, height: diameter)
    case .text:
      return TextLayout.outerBounds(
        origin: first, text: text, style: style, runs: textRuns, scale: scale)
    default: return box
    }
  }
  func path(_ scale: CGFloat) -> CGPath {
    let path = CGMutablePath()
    if oval {
      path.addEllipse(in: box)
      return path
    }
    if region == .rectangle {
      path.addRect(box)
      return path
    }
    switch tool {
    case .brush, .highlighter, .polyline:
      if !points.isEmpty {
        path.addLines(between: points)
        if points.count == 1 { path.addLine(to: CGPoint(x: first.x + 0.01, y: first.y)) }
      }
    case .line, .arrow:
      path.addLines(between: [first, last])
      if tool == .arrow { path.addPath(heads(scale)) }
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
    if cutouts?.contains(where: { $0.path(from: first).contains(point) }) == true { return false }
    let outline = path(scale)
    if solidHead && heads(scale).contains(point) { return true }
    if tool == .text || tool == .number || tool == .redact || tool.filtered
      || region != .standard || (tool.shape && style.filled)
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
    for cut in cutouts ?? [] where tool != .redact {
      c.addRect(c.boundingBoxOfClipPath.insetBy(dx: -1, dy: -1))
      c.addPath(cut.path(from: first))
      c.clip(using: .evenOdd)
    }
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
      if solidHead {
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        c.move(to: first)
        c.addLine(to: last)
        c.strokePath()
        c.addPath(heads(scale))
        c.fillPath()
        c.endTransparencyLayer()
      } else {
        c.addPath(path(scale))
        if tool.shape && style.filled || region != .standard {
          c.fillPath()
        } else {
          c.strokePath()
        }
      }
    case .text:
      let textRect = TextLayout.textRect(
        origin: first, text: text, style: style, runs: textRuns, scale: scale)
      TextLayout.drawText(
        text, in: textRect, style: style, runs: textRuns, scale: scale, context: c)
    case .number:
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
      var attrs = textAttributes(scale)
      if style.square { c.fill(r) } else { c.fillEllipse(in: r) }
      let fg = ink.usingColorSpace(.sRGB) ?? ink
      let luminance =
        fg.redComponent * 0.299 + fg.greenComponent * 0.587 + fg.blueComponent * 0.114
      attrs[.foregroundColor] = luminance > 0.62 ? NSColor.black : NSColor.white
      let size = text.size(withAttributes: attrs)
      let origin = CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2)
      text.draw(at: origin, withAttributes: attrs)
      NSGraphicsContext.restoreGraphicsState()
    case .mosaic, .blur, .loupe:
      guard !r.isEmpty, let image = c.makeImage() else { return }
      let work = CGRect(origin: origin, size: image.pixelBounds.size)
      // Transform the boundary, never the sampled pixels.
      let boundary = path(scale)
      let clipped = renderBounds(scale).intersection(work)
      guard !clipped.isEmpty,
        let src = image.cropping(
          to: CGRect(
            x: clipped.minX - work.minX, y: work.maxY - clipped.maxY, width: clipped.width,
            height: clipped.height))
      else { return }
      if tool == .loupe {
        c.saveGState()
        c.addPath(boundary)
        c.clip()
        c.concatenate(rotation(scale).inverted())
        let factor = style.magnification
        c.translateBy(x: r.midX, y: r.midY)
        c.scaleBy(x: factor, y: factor)
        c.translateBy(x: -r.midX, y: -r.midY)
        c.draw(src, in: clipped)
        c.restoreGState()
        c.strokeEllipse(in: r)
        return
      }
      c.addPath(boundary)
      c.clip()
      c.concatenate(rotation(scale).inverted())
      let im = CIImage(cgImage: src)
      let out = im.clampedToExtent().applyingFilter(
        tool == .mosaic ? "CIPixellate" : "CIGaussianBlur",
        parameters: [tool == .mosaic ? kCIInputScaleKey : kCIInputRadiusKey: style.strength * scale]
      )
      if let part = filters().createCGImage(out, from: im.extent) { c.draw(part, in: clipped) }
    case .move, .eraser: break
    case .redact:
      c.setFillColor(NSColor.black.cgColor)
      guard !r.isEmpty else { return }
      c.setShouldAntialias(false)
      c.fill(maskRect)
    }
  }
}

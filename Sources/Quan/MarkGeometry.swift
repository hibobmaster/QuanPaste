import AppKit

enum MarkRegion: String, Codable, CaseIterable {
  case standard, rectangle, ellipse, circle
  func title(for tool: AnnotationTool) -> String {
    switch self {
    case .standard: return tool == .eraser ? tr("整项", "整項", "Object") : tr("笔迹", "筆跡", "Stroke")
    case .rectangle: return tr("矩形", "矩形", "Rectangle")
    case .ellipse: return tr("椭圆", "橢圓", "Ellipse")
    case .circle: return tr("正圆", "正圓", "Circle")
    }
  }
}
enum ArrowHead: String, Codable, CaseIterable {
  case open, triangle, dart, diamond, dot
  var label: String {
    switch self {
    case .open: return "→"
    case .triangle: return "▶"
    case .dart: return "➤"
    case .diamond: return "◆"
    case .dot: return "●"
    }
  }
}
extension AnnotationTool {
  var regions: [MarkRegion] {
    switch self {
    case .highlighter, .eraser: return MarkRegion.allCases
    case .mosaic, .blur: return [.rectangle, .ellipse, .circle]
    default: return []
    }
  }
}
extension AnnotationStyle {
  func region(for tool: AnnotationTool) -> MarkRegion {
    if let region, tool.regions.contains(region) { return region }
    return tool.regions.first ?? .standard
  }
}

// Store cutouts in unrotated coordinates relative to the annotation's first point.
// They follow edits and cropped histories without keeping a copy of the bitmap.
struct Cutout: Codable, Equatable {
  var rect: CGRect
  let ellipse: Bool
  let angle: CGFloat
  func path(from first: CGPoint) -> CGPath {
    let local =
      ellipse ? CGPath(ellipseIn: rect, transform: nil) : CGPath(rect: rect, transform: nil)
    var transform = CGAffineTransform(translationX: first.x, y: first.y).rotated(by: angle)
    return local.copy(using: &transform)!
  }
}

extension Annotation {
  var region: MarkRegion { style.region(for: tool) }
  var stroke: Bool { tool.freehand && region == .standard }
  var oval: Bool { region == .ellipse || region == .circle }
  var solidHead: Bool { tool == .arrow && (style.head ?? .open) != .open }

  func erased(by eraser: Annotation, scale: CGFloat) -> Annotation {
    guard tool != .redact, !eraser.box.isEmpty,
      visualBox(scale).insetBy(dx: -style.width * scale, dy: -style.width * scale).intersects(
        eraser.box)
    else { return self }
    var copy = self
    let anchor = first.applying(rotation(scale))
    let hole = Cutout(
      rect: eraser.box.offsetBy(dx: -anchor.x, dy: -anchor.y), ellipse: eraser.oval, angle: -angle)
    copy.cutouts = (cutouts ?? []) + [hole]
    return copy
  }

  func heads(_ scale: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let shape = style.head ?? .open
    func add(_ start: CGPoint, _ end: CGPoint) {
      let t = atan2(end.y - start.y, end.x - start.x)
      let length = max(10, style.width * 3 + 5) * scale
      let transform = CGAffineTransform(translationX: end.x, y: end.y).rotated(by: t).scaledBy(
        x: length, y: length)
      if shape == .open {
        path.addLines(
          between: [
            CGPoint(x: -cos(0.48), y: -sin(0.48)), .zero, CGPoint(x: -cos(0.48), y: sin(0.48)),
          ], transform: transform)
      } else if shape == .dot {
        path.addEllipse(in: CGRect(x: -0.8, y: -0.4, width: 0.8, height: 0.8), transform: transform)
      } else {
        let x: CGFloat = shape == .diamond ? -0.6 : -1
        var vertices = [CGPoint.zero, CGPoint(x: x, y: 0.5)]
        if shape == .dart || shape == .diamond {
          vertices.append(CGPoint(x: shape == .dart ? -0.7 : -1.2, y: 0))
        }
        vertices.append(CGPoint(x: x, y: -0.5))
        path.addLines(between: vertices, transform: transform)
        path.closeSubpath()
      }
    }
    if style.arrow != .reverse { add(first, last) }
    if style.arrow != .forward { add(last, first) }
    return path
  }
}

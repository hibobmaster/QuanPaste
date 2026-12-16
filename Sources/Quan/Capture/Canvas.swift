package import AppKit

/// The view stays screen-sized even when the underlying document is tens of
/// thousands of pixels tall. Only document coordinates move during scrolling.
struct Canvas {
  let image: CGSize
  let viewport: CGRect
  let header: CGRect
  var scale: CGFloat  // pixels per view point
  var origin: CGPoint
  init(image: CGSize, frame: CGRect, scale: CGFloat) {
    self.image = image
    let width = max(1, frame.width - 32)
    header = CGRect(x: frame.minX + 16, y: frame.maxY - 34, width: width, height: 34)
    viewport = CGRect(
      x: header.minX, y: frame.minY + 98, width: width, height: max(1, frame.height - 132))
    self.scale = max(scale, image.width / max(1, viewport.width))
    origin = CGPoint(
      x: viewport.midX - image.width / self.scale / 2, y: viewport.maxY - image.height / self.scale)
    clamp()
  }
  mutating func clamp() {
    func position(_ p: CGFloat, _ size: CGFloat, _ minValue: CGFloat, _ maxValue: CGFloat)
      -> CGFloat
    {
      size < maxValue - minValue
        ? (minValue + maxValue - size) / 2 : min(minValue, max(p, maxValue - size))
    }
    origin.x = position(origin.x, image.width / scale, viewport.minX, viewport.maxX)
    origin.y = position(origin.y, image.height / scale, viewport.minY, viewport.maxY)
  }
  var visiblePixels: CGRect {
    let clip = CGRect(
      origin: point(viewport.origin),
      size: CGSize(width: viewport.width * scale, height: viewport.height * scale))
    return clip.integral.intersection(CGRect(origin: .zero, size: image))
  }
  func point(_ p: CGPoint) -> CGPoint {
    CGPoint(x: (p.x - origin.x) * scale, y: (p.y - origin.y) * scale)
  }
  mutating func zoom(by amount: CGFloat, at p: CGPoint) {
    let before = point(p)
    scale = min(max(8, image.width / viewport.width), max(0.125, scale / amount))
    origin = CGPoint(x: p.x - before.x / scale, y: p.y - before.y / scale)
    clamp()
  }
}

extension Editor {
  func drawHeader(_ canvas: Canvas, region: CGRect) {
    let area = canvas.header
    let title = dimensions(region) + "   \(Int((session.document.scale / scale * 100).rounded()))%"
    let attrs: [NSAttributedString.Key: Any] = [
      .foregroundColor: NSColor.white,
      .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium),
    ]
    let size = title.size(withAttributes: attrs)
    title.draw(
      at: CGPoint(x: area.minX, y: floor(area.midY - size.height / 2)), withAttributes: attrs)
    let hint = maskMessage ?? tr("canvas.scroll_to_pan_scroll")
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .right
    paragraph.lineBreakMode = .byTruncatingTail
    let hintAttrs: [NSAttributedString.Key: Any] = [
      .paragraphStyle: paragraph, .font: NSFont.systemFont(ofSize: 13, weight: .medium),
      .foregroundColor: maskMessage == nil ? NSColor.lightGray : NSColor.white,
    ]
    let height = ceil(hint.size(withAttributes: hintAttrs).height)
    let left = ceil(area.minX + size.width + 12)
    guard area.maxX > left else { return }
    hint.draw(
      in: CGRect(
        x: left, y: floor(area.midY - height / 2), width: area.maxX - left, height: height),
      withAttributes: hintAttrs)
  }
}

extension Agent {
  @MainActor @discardableResult package func edit(
    _ document: ImageDocument, on screen: NSScreen? = nil
  )
    -> Editor?
  {
    guard !busy, panels.isEmpty, let target = screen ?? NSScreen.main else { return nil }
    let frame = target.visibleFrame.insetBy(dx: 16, dy: 16)
    let p = Panel(frame)
    p.level = .floating
    p.acceptsMouseMovedEvents = true
    let editor = Editor(
      document.source, frame, false, document: document, environment: environment)
    p.contentView = editor
    panels.append(p)
    p.orderFrontRegardless()
    p.makeKey()
    p.makeFirstResponder(editor)
    return editor
  }
}

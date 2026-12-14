import AppKit

/// The view stays screen-sized even when the underlying document is tens of
/// thousands of pixels tall. Only document coordinates move during scrolling.
struct Canvas {
  let image: CGSize
  let viewport: CGRect
  var scale: CGFloat  // pixels per view point
  var origin: CGPoint
  init(image: CGSize, frame: CGRect, scale: CGFloat) {
    self.image = image
    viewport = frame.insetBy(dx: 16, dy: 0).insetBy(dx: 0, dy: 54).offsetBy(dx: 0, dy: 44)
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

extension Agent {
  @MainActor @discardableResult func edit(_ document: ImageDocument, on screen: NSScreen? = nil)
    -> Editor?
  {
    guard panels.isEmpty, let target = screen ?? NSScreen.main else { return nil }
    let frame = target.visibleFrame.insetBy(dx: 16, dy: 16)
    let p = Panel(frame)
    p.level = .floating
    p.acceptsMouseMovedEvents = true
    let editor = Editor(document.source, frame, false, document: document)
    p.contentView = editor
    panels.append(p)
    p.orderFrontRegardless()
    p.makeKey()
    p.makeFirstResponder(editor)
    return editor
  }
}

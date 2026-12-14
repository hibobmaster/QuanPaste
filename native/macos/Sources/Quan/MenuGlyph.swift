import AppKit

enum MenuGlyph {
  static var image: NSImage {
    let glyph = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
      NSColor.black.setFill()
      NSColor.black.setStroke()
      let ring = NSBezierPath(
        roundedRect: NSRect(x: 1, y: 2, width: 15, height: 15), xRadius: 5, yRadius: 5)
      ring.append(
        NSBezierPath(
          roundedRect: NSRect(x: 3.5, y: 4.5, width: 10, height: 10), xRadius: 2.75, yRadius: 2.75))
      ring.windingRule = .evenOdd
      ring.fill()
      let tail = NSBezierPath()
      tail.lineCapStyle = .round
      tail.lineWidth = 2.5
      tail.move(to: CGPoint(x: 11, y: 7))
      tail.line(to: CGPoint(x: 15.5, y: 2.5))
      tail.stroke()
      return true
    }
    glyph.isTemplate = true
    glyph.accessibilityDescription = "QuanPaste"
    return glyph
  }
}

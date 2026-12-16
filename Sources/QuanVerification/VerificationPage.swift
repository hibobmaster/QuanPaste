package import AppKit
import Quan

/// A repeatable, text-heavy scroll view with varying line lengths and sparse
/// whitespace. Used by the on-device verifier and the pixel comparison tests.
package struct VerificationPage {
  package let bitmap: CGImage
  @MainActor package init(width: Int, height: Int, density: CGFloat = 1) throws {
    guard let c = RenderPipeline.bitmap(width, height) else { throw CocoaError(.fileReadTooLarge) }
    c.setFillColor(CGColor.white)
    c.fill(CGRect(x: 0, y: 0, width: width, height: height))
    c.scaleBy(x: density, y: density)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    let w = CGFloat(width) / density
    let h = CGFloat(height) / density
    for i in 0...Int(h / 47) {
      let y = h - CGFloat(i * 47) - 36
      let swatch = NSColor(
        srgbRed: CGFloat(i * 47 % 173) / 255, green: CGFloat(i * 23 % 144) / 255, blue: 0.72,
        alpha: 1)
      c.setFillColor(swatch.cgColor)
      c.fillEllipse(in: CGRect(x: 24, y: y + 2, width: 20, height: 20))
      let text =
        String(format: "%03d   QuanPaste    ", i) + String(repeating: "长图 ", count: 1 + i * 3 % 5)
      text.draw(
        at: CGPoint(x: 58, y: y),
        withAttributes: [
          .font: NSFont.monospacedSystemFont(ofSize: 17, weight: .medium),
          .foregroundColor: NSColor.black,
        ])
      c.setFillColor(CGColor(gray: 0.94, alpha: 1))
      c.fill(CGRect(x: 18, y: y - 8, width: w - 36, height: 1))
      c.setFillColor(swatch.cgColor)
      let length = min(max(0, w - 505), CGFloat(12 + i * 71 % 218))
      c.fill(CGRect(x: w - length - 22, y: y + 9, width: length, height: 5))
    }
    guard let img = c.makeImage() else { throw CocoaError(.fileReadUnknown) }
    bitmap = img
  }
  package func frame(_ offset: Int, height: Int, top: Int = 0, bottom: Int = 0) throws -> CGImage {
    let width = bitmap.width
    guard let slice = bitmap.cropping(to: CGRect(x: 0, y: offset, width: width, height: height)),
      slice.height == height, let c = RenderPipeline.bitmap(width, height)
    else { throw CocoaError(.fileReadTooLarge) }
    c.draw(slice, in: slice.pixelBounds)
    c.setFillColor(CGColor(gray: 0.12, alpha: 1))
    c.fill(CGRect(x: 0, y: height - top, width: width, height: top))
    c.setFillColor(CGColor(gray: 0.76, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: width, height: bottom))
    guard let img = c.makeImage() else { throw CocoaError(.fileReadUnknown) }
    return img
  }
}

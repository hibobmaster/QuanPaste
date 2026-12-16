package import CoreGraphics
import Foundation

package struct VerticalStitcher {
  package enum Outcome: Equatable {
    case accepted(Int)
    case duplicate, backward, uncertain, limit
  }
  struct Tail {
    let image: CGImage
    let lines: ScanLines
    let start: Int
  }
  struct StepMargin {
    let left: Int
    let right: Int
    let bandTop: Int
    let bandBottom: Int
  }
  let firstImage: CGImage
  var tail: Tail
  private var undoStack = [Tail]()
  private var strips = [CGImage]()
  var stepMargins = [StepMargin]()
  private let maxPixels: Int
  private let maxUndo: Int
  private(set) var height: Int
  private(set) var lastShift: Int?
  private(set) var lastScrollableSpan: Int?
  var width: Int { tail.image.width }
  var count: Int { strips.count + 1 }
  var canUndo: Bool { !undoStack.isEmpty }
  var undoCount: Int { undoStack.count }

  package init?(_ image: CGImage, maxPixels: Int = 100_000_000, maxUndo: Int = 1) {
    guard max(image.height, image.width) <= 65535, image.width * image.height <= maxPixels,
      let lines = ScanLines(image)
    else { return nil }
    firstImage = image
    tail = Tail(image: image, lines: lines, start: 0)
    height = image.height
    self.maxPixels = maxPixels
    self.maxUndo = max(1, maxUndo)
  }

  package mutating func append(_ image: CGImage, hintShift: Int? = nil) -> Outcome {
    guard image.width == width, image.height == tail.image.height, let lines = ScanLines(image)
    else { return .uncertain }
    if tail.lines.unchanged(lines) { return .duplicate }
    if let match = tail.lines.match(
      lines, after: tail.start, prevImage: tail.image, nextImage: image,
      hintShift: hintShift ?? lastShift)
    {
      let newHeight = height + match.shift
      guard newHeight <= 65535, newHeight * width <= maxPixels else { return .limit }
      let rows = match.seam + match.shift - tail.start
      guard rows > 0,
        let crop = tail.image.cropping(
          to: CGRect(x: 0, y: tail.start, width: width, height: rows)),
        let ctx = RenderPipeline.bitmap(width, rows)
      else { return .uncertain }
      ctx.draw(crop, in: crop.pixelBounds)
      guard let strip = ctx.makeImage() else { return .uncertain }
      let bandBottom = min(tail.image.height, match.bandEnd + match.shift)
      let (leftStatic, rightStatic) = Self.detectStationaryMargins(
        tail.image, image, bandTop: match.bandTop, bandEnd: bandBottom)
      strips.append(strip)
      stepMargins.append(
        StepMargin(
          left: leftStatic, right: rightStatic, bandTop: match.bandTop, bandBottom: bandBottom))
      undoStack.append(tail)
      if undoStack.count > maxUndo { undoStack.removeFirst() }
      tail = Tail(image: image, lines: lines, start: match.seam)
      height = newHeight
      lastShift = match.shift
      lastScrollableSpan = match.scrollableSpan
      return .accepted(match.shift)
    }
    // Check if the user scrolled slightly upward / rubber-band bounced back.
    if lines.match(tail.lines, after: 0, prevImage: image, nextImage: tail.image) != nil {
      return .backward
    }
    return .uncertain
  }

  mutating func undo() {
    guard let previous = undoStack.popLast(), let last = strips.popLast() else { return }
    _ = stepMargins.popLast()
    height -= last.height + previous.start - tail.start
    tail = previous
  }


  package func image(previewHeight: Int? = nil) -> CGImage? {
    let scale =
      previewHeight.map { min(1, CGFloat($0) / CGFloat(height), 160 / CGFloat(width)) } ?? 1
    let outWidth = max(1, Int((CGFloat(width) * scale).rounded()))
    let outHeight = max(1, Int((CGFloat(height) * scale).rounded()))
    guard let c = RenderPipeline.bitmap(outWidth, outHeight),
      let end = tail.image.cropping(
        to: CGRect(x: 0, y: tail.start, width: width, height: tail.image.height - tail.start))
    else { return nil }
    var used = 0
    for segment in strips + [end] {
      let top = outHeight - used * outHeight / height
      used += segment.height
      let bottom = outHeight - used * outHeight / height
      if top > bottom {
        c.draw(segment, in: CGRect(x: 0, y: bottom, width: outWidth, height: top - bottom))
      }
    }
    compositeSidebars(
      into: c, outWidth: outWidth, outHeight: outHeight, windowStart: 0, visibleHeight: height)
    return c.makeImage()
  }

  /// Renders the bottom/newest portion of the stitched image at readable width so long
  /// captures remain legible in the live controls panel instead of shrinking to a thin sliver.
  func tailPreview(maxWidth: Int = 348, maxHeight: Int = 320) -> CGImage? {
    guard
      let end = tail.image.cropping(
        to: CGRect(x: 0, y: tail.start, width: width, height: tail.image.height - tail.start))
    else { return nil }
    let segments = strips + [end]
    let aspectHeight = Int((CGFloat(width) * CGFloat(maxHeight) / CGFloat(maxWidth)).rounded())
    let visibleSourceHeight = min(height, max(tail.image.height, aspectHeight))
    let scale = min(
      1, CGFloat(maxWidth) / CGFloat(width), CGFloat(maxHeight) / CGFloat(visibleSourceHeight))
    let outWidth = max(1, Int((CGFloat(width) * scale).rounded()))
    let outHeight = max(1, Int((CGFloat(visibleSourceHeight) * scale).rounded()))
    guard let c = RenderPipeline.bitmap(outWidth, outHeight) else { return nil }
    let windowStart = height - visibleSourceHeight
    var cursor = 0
    for segment in segments {
      let segStart = cursor
      let segEnd = cursor + segment.height
      cursor = segEnd
      guard segEnd > windowStart else { continue }
      let localStart = max(0, windowStart - segStart)
      let drawSource: CGImage
      if localStart > 0 {
        guard
          let slice = segment.cropping(
            to: CGRect(x: 0, y: localStart, width: width, height: segment.height - localStart))
        else { continue }
        drawSource = slice
      } else {
        drawSource = segment
      }
      let relTop = max(0, segStart - windowStart)
      let relBottom = segEnd - windowStart
      let top = outHeight - relTop * outHeight / visibleSourceHeight
      let bottom = outHeight - relBottom * outHeight / visibleSourceHeight
      if top > bottom {
        c.draw(drawSource, in: CGRect(x: 0, y: bottom, width: outWidth, height: top - bottom))
      }
    }
    compositeSidebars(
      into: c, outWidth: outWidth, outHeight: outHeight, windowStart: windowStart,
      visibleHeight: visibleSourceHeight)
    return c.makeImage()
  }
}

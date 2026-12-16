package import CoreGraphics
import Foundation

/// A horizontal RGB + luminance sample for each source scanline, in top-to-bottom order.
/// Keeps vertical resolution intact so integer offsets are exact even on Retina.
package struct ScanLines {
  let height: Int
  let stride = 96
  package let bytes: [UInt8]
  let rgba: [UInt8]
  let keys: [UInt64]
  let textured: [Bool]

  var innerStart: Int { 2 }
  var innerEnd: Int { stride - 3 }
  var innerCount: Int { innerEnd - innerStart }

  package init?(_ image: CGImage) {
    height = image.height
    guard height > 0,
      let ctx = CGContext(
        data: nil, width: stride, height: height, bitsPerComponent: 8, bytesPerRow: stride * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    ctx.interpolationQuality = .medium
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: stride, height: height))
    guard let pointer = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    let rgbaCount = height * stride * 4
    let raw = withExtendedLifetime(ctx) {
      Array(UnsafeBufferPointer(start: pointer, count: rgbaCount))
    }
    rgba = raw

    var gray = [UInt8](repeating: 0, count: height * stride)
    var hashes = [UInt64]()
    hashes.reserveCapacity(height)
    var tex = [Bool](repeating: false, count: height)

    let iStart = 2
    let iEnd = stride - 3
    for y in 0..<height {
      let rowBase = y * stride
      var hash: UInt64 = 1_469_598_103_934_665_603
      var minL: UInt8 = 255
      var maxL: UInt8 = 0
      for x in 0..<stride {
        let p = (rowBase + x) * 4
        let r = Int(raw[p])
        let g = Int(raw[p + 1])
        let b = Int(raw[p + 2])
        let l = UInt8((77 * r + 150 * g + 29 * b) >> 8)
        gray[rowBase + x] = l
        if x >= iStart && x < iEnd {
          if l < minL { minL = l }
          if l > maxL { maxL = l }
          let q = UInt64(((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3))
          hash = (hash ^ q) &* 1_099_511_628_211
        }
      }
      hashes.append(hash)
      tex[y] = Int(maxL) - Int(minL) > 10
    }
    bytes = gray
    keys = hashes
    textured = tex
  }

  @inline(__always)
  func pixelDiff(_ y: Int, _ next: ScanLines, _ row: Int, _ x: Int) -> Int {
    let i = (y * stride + x) * 4
    let j = (row * stride + x) * 4
    let dr = abs(Int(rgba[i]) - Int(next.rgba[j]))
    let dg = abs(Int(rgba[i + 1]) - Int(next.rgba[j + 1]))
    let db = abs(Int(rgba[i + 2]) - Int(next.rgba[j + 2]))
    return max(dr, max(dg, db))
  }

  func error(_ y: Int, _ next: ScanLines, _ row: Int) -> Int {
    var error = 0
    for x in innerStart..<innerEnd {
      error += min(48, pixelDiff(y, next, row, x))
    }
    return error
  }

  func unchanged(_ next: ScanLines) -> Bool {
    guard height == next.height else { return false }
    if keys == next.keys { return true }
    var different = 0
    var minX = stride
    var maxX = 0
    var changed = 0
    let rowLimit = innerCount / 3
    for y in 0..<height where error(y, next, y) > rowLimit {
      different += 1
      if different > max(2, height / 5) { return false }
      for x in innerStart..<innerEnd where pixelDiff(y, next, y, x) > 4 {
        minX = min(minX, x)
        maxX = max(maxX, x)
        changed += 1
      }
      // Ignore small localized changes such as a blinking insertion point.
      if different > height / 150 && (maxX - minX >= 12 || changed > height * stride / 125) {
        return false
      }
    }
    return true
  }

  /// True when vertical scroll motion has settled, even if a small localized
  /// widget (blinking caret, spinner, GIF, fading overlay scrollbar) is still animating.
  func isSettled(_ next: ScanLines) -> Bool {
    guard height == next.height else { return false }
    if unchanged(next) { return true }
    var texturedTotal = 0
    var texturedChanged = 0
    var changedRows = 0
    var changedPixels = 0
    var minX = stride
    var maxX = 0
    let rowLimit = max(8, innerCount / 3)
    for y in 0..<height {
      let isTex = textured[y] || next.textured[y]
      if isTex { texturedTotal += 1 }
      let e = error(y, next, y)
      if e > rowLimit {
        changedRows += 1
        if isTex { texturedChanged += 1 }
        for x in innerStart..<innerEnd where pixelDiff(y, next, y, x) > 6 {
          minX = min(minX, x)
          maxX = max(maxX, x)
          changedPixels += 1
        }
      }
    }
    if changedRows == 0 { return true }
    // Narrow vertical band (e.g. fading inner scrollbar or side indicator).
    if maxX >= minX && (maxX - minX) < stride / 7 && changedPixels * 100 <= height * innerCount * 12 {
      return true
    }
    // Majority of textured rows are completely stationary in-place (local GIF/spinner/clock).
    if texturedTotal >= 8 && texturedChanged * 100 <= texturedTotal * 18
      && changedPixels * 100 <= height * innerCount * 16
    {
      return true
    }
    return false
  }

  struct Match {
    let shift: Int
    let seam: Int
    let bandTop: Int
    let bandEnd: Int
    var scrollableSpan: Int { bandEnd - bandTop + shift }
  }

}

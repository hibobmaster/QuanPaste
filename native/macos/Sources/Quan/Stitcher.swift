import CoreGraphics
import Foundation

/// A horizontal luminance sample for each source scanline, in top-to-bottom order.
/// Keep vertical resolution intact so integer offsets are exact even on Retina.
struct ScanLines {
  let height: Int
  let stride = 64
  let bytes: [UInt8]
  let keys: [UInt64]
  init?(_ image: CGImage) {
    height = image.height
    guard
      let gray = CGContext(
        data: nil, width: stride, height: height, bitsPerComponent: 8, bytesPerRow: stride,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return nil }
    gray.interpolationQuality = .medium
    gray.draw(image, in: CGRect(x: 0, y: 0, width: stride, height: height))
    guard let pointer = gray.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    let size = height * stride
    bytes = withExtendedLifetime(gray) {
      Array(UnsafeBufferPointer(start: pointer, count: size))
    }
    var hashes = [UInt64]()
    for y in 0..<height {
      var hash: UInt64 = 1_469_598_103_934_665_603
      // Ignore a possible scrollbar.
      for x in 1..<(stride - 2) {
        hash = (hash ^ UInt64(bytes[y * stride + x] >> 3)) &* 1_099_511_628_211
      }
      hashes.append(hash)
    }
    keys = hashes
  }
  func error(_ y: Int, _ next: ScanLines, _ row: Int) -> Int {
    var error = 0
    for x in 1..<(stride - 2) {
      error += min(48, abs(Int(bytes[y * stride + x]) - Int(next.bytes[row * stride + x])))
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
    for y in 0..<height where error(y, next, y) > stride / 3 {
      different += 1
      if different > max(2, height / 5) { return false }
      for x in 1..<(stride - 2)
      where abs(Int(bytes[y * stride + x]) - Int(next.bytes[y * stride + x])) > 4 {
        minX = min(minX, x)
        maxX = max(maxX, x)
        changed += 1
      }
      // Ignore small localized changes such as a blinking insertion point.
      if different > height / 150 && (maxX - minX >= 8 || changed > height * stride / 125) {
        return false
      }
    }
    return true
  }

  struct Match {
    let shift: Int
    let seam: Int
  }
  /// Vote for offsets using distinct rows. Verify the winning offsets against
  /// pixels rather than relying on hashes, including for repeated list rows.
  func match(_ next: ScanLines, after start: Int) -> Match? {
    guard height == next.height else { return nil }
    // Identify the portion that actually changed. A stationary toolbar can
    // otherwise make a shift by a single list row look better than the true one.
    let difference = (0..<height).map { error($0, next, $0) }
    guard let top = difference.firstIndex(where: { $0 > 12 }),
      let last = difference.lastIndex(where: { $0 > 12 })
    else { return nil }
    let end = last + 1
    let span = end - top
    let overlap = max(12, span / 8)
    guard span > overlap else { return nil }
    var rows = [UInt64: [Int]]()
    for row in top..<end {
      let key = keys[row]
      guard (rows[key]?.count ?? 0) < 9 else { continue }
      rows[key, default: []].append(row)
    }
    var votes = [Int: Int]()
    for row in top..<end {
      let key = next.keys[row]
      guard let candidates = rows[key], candidates.count <= 8 else { continue }
      for index in candidates where index > row && index - row <= span - overlap {
        votes[index - row, default: 0] += 1
      }
    }
    var candidates = votes.sorted { $0.value > $1.value }.prefix(8).map(\.key)
    if (votes.values.max() ?? 0) < max(4, span / 100) {
      // Antialiased text or animated margins may change every row hash.
      // Score a sparse grid, then verify only the strongest candidates.
      var rough = [(Int, Double)]()
      for shift in 1...(span - overlap) {
        var good = 0
        var total = 0
        for y in Swift.stride(from: top, to: end - shift, by: max(1, (span - shift) / 36)) {
          var delta = 0
          for x in Swift.stride(from: 3, to: stride - 2, by: 5) {
            delta += min(
              40, abs(Int(bytes[(y + shift) * stride + x]) - Int(next.bytes[y * stride + x])))
          }
          if delta <= 24 { good += 1 }
          total += 1
        }
        rough.append((shift, Double(good) / Double(total)))
      }
      candidates += rough.sorted { $0.1 > $1.1 }.prefix(10).map { $0.0 }
    }
    var scored = [(Match, Double)]()
    for d in Set(candidates) {
      var good = [Int]()
      var evidence = 0
      var possible = 0
      var bad = 0
      var exact = 0
      let count = span - d
      for y in top..<(end - d) {
        let delta = error(y + d, next, y)
        if delta <= stride * 3 {
          if y + d > start { good.append(y) }
        } else {
          bad += 1
        }
        // Score meaningful rows only. Blank bands common to many pages
        // must not vote for every multiple of the same line spacing.
        if difference[y] > 12 {
          possible += 1
          if delta <= stride * 2 && delta * 2 < difference[y] {
            evidence += 1
            if delta <= 8 { exact += 1 }
          }
        }
      }
      guard good.count >= max(3, overlap / 8), bad * 100 <= count * 30,
        evidence >= max(4, count / 80), evidence * 2 >= possible
      else { continue }
      let seam = good[good.count / 2]
      let confidence =
        (Double(evidence) + 0.55 * Double(exact)) / Double(possible)
        - Double(bad) / Double(count) + 0.035 * Double(count) / Double(span)
      scored.append((Match(shift: d, seam: seam), confidence))
    }
    scored.sort { $0.1 > $1.1 }
    guard let best = scored.first else { return nil }
    if scored.count > 1, scored[1].1 > best.1 * 0.975 { return nil }
    return best.0
  }
}

/// Each accepted frame contributes one independent strip. Keep just one
/// previous full frame for undo, not the overlapping source of every strip.
struct VerticalStitcher {
  enum Outcome: Equatable {
    case accepted(Int)
    case duplicate, uncertain, limit
  }
  private struct Tail {
    let image: CGImage
    let lines: ScanLines
    let start: Int
  }
  private var tail: Tail
  private var previous: Tail?
  private var strips = [CGImage]()
  private let maxPixels: Int
  private(set) var height: Int
  var width: Int { tail.image.width }
  var count: Int { strips.count + 1 }
  var canUndo: Bool { previous != nil }
  init?(_ image: CGImage, maxPixels: Int = 100_000_000) {
    guard max(image.height, image.width) <= 65535, image.width * image.height <= maxPixels,
      let lines = ScanLines(image)
    else { return nil }
    tail = Tail(image: image, lines: lines, start: 0)
    height = image.height
    self.maxPixels = maxPixels
  }
  mutating func append(_ image: CGImage) -> Outcome {
    guard image.width == width, image.height == tail.image.height, let lines = ScanLines(image)
    else { return .uncertain }
    if tail.lines.unchanged(lines) { return .duplicate }
    guard let match = tail.lines.match(lines, after: tail.start) else { return .uncertain }
    let newHeight = height + match.shift
    guard newHeight <= 65535, newHeight * width <= maxPixels else { return .limit }
    let rows = match.seam + match.shift - tail.start
    guard rows > 0,
      let crop = tail.image.cropping(to: CGRect(x: 0, y: tail.start, width: width, height: rows)),
      let ctx = RenderPipeline.bitmap(width, rows)
    else { return .uncertain }
    ctx.draw(crop, in: crop.pixelBounds)
    guard let strip = ctx.makeImage() else { return .uncertain }
    strips.append(strip)
    previous = tail
    tail = Tail(image: image, lines: lines, start: match.seam)
    height = newHeight
    return .accepted(match.shift)
  }
  mutating func undo() {
    guard let previous, let last = strips.popLast() else { return }
    height -= last.height + previous.start - tail.start
    tail = previous
    self.previous = nil
  }
  func image(previewHeight: Int? = nil) -> CGImage? {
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
    return c.makeImage()
  }
}

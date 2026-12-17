import AppKit

// Each sample needs just two bits (vertical and horizontal Sobel thresholds).
package struct Edges {
  let width: Int, height: Int
  let step: CGFloat
  private(set) var map: [UInt8]

  init(_ image: CGImage) {
    let stride = max(1, image.width / 1600)
    step = CGFloat(stride)
    width = image.width / stride
    height = image.height / stride
    map = [UInt8](repeating: 0, count: (width * height + 3) / 4)
    guard width > 8, height > 8 else { return }
    if !readBGRA(image, stride: stride) {
      let w = width, h = height
      var gray = [UInt8](repeating: 0, count: w * h)
      gray.withUnsafeMutableBytes { bytes in
        let ctx = CGContext(
          data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
        ctx?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      }
      for y in 1..<(h - 1) {
        detect(gray, y: y, above: (y - 1) * w, center: y * w, below: (y + 1) * w)
      }
    }
  }

  private mutating func detect(_ gray: [UInt8], y: Int, above: Int, center: Int, below: Int) {
    for x in 1..<(width - 1) {
      let a = Int(gray[above + x - 1])
      let b = Int(gray[above + x + 1])
      let c = Int(gray[below + x - 1])
      let d = Int(gray[below + x + 1])
      let gx = b + d - a - c + 2 * (Int(gray[center + x + 1]) - Int(gray[center + x - 1]))
      let gy = c + d - a - b + 2 * (Int(gray[below + x]) - Int(gray[above + x]))
      let flags: UInt8 = (abs(gx) > 56 ? 1 : 0) | (abs(gy) > 56 ? 2 : 0)
      if flags != 0 {
        let i = y * width + x
        map[i / 4] |= flags << ((i % 4) * 2)
      }
    }
  }

  // Read padded ScreenCaptureKit rows directly. Only the previous two and
  // current luma rows are needed to finish the middle row of the Sobel filter.
  private mutating func readBGRA(_ image: CGImage, stride: Int) -> Bool {
    let row = image.bytesPerRow
    guard image.bitsPerComponent == 8, image.bitsPerPixel == 32,
      image.bitmapInfo.rawValue == CGBitmapInfo.byteOrder32Little.rawValue
        | CGImageAlphaInfo.premultipliedFirst.rawValue,
      image.colorSpace?.model == .rgb, row >= image.width * 4,
      let data = image.dataProvider?.data, CFDataGetLength(data) / row >= image.height
    else { return false }
    return withExtendedLifetime(data) {
      guard let pixels = CFDataGetBytePtr(data) else { return false }
      var gray = [UInt8](repeating: 0, count: 3 * width)
      for y in 0..<height {
        let line = pixels.advanced(by: (y * stride + stride / 2) * row)
        let offset = (y % 3) * width
        for x in 0..<width {
          let i = (x * stride + stride / 2) * 4
          let blue = 29 * Int(line[i])
          let green = 150 * Int(line[i + 1])
          let red = 77 * Int(line[i + 2])
          gray[offset + x] = UInt8((blue + green + red) >> 8)
        }
        if y >= 2 {
          detect(
            gray, y: y - 1, above: ((y - 2) % 3) * width,
            center: ((y - 1) % 3) * width, below: offset)
        }
      }
      return true
    }
  }

  private func hasVerticalEdge(_ x: Int, _ y: Int) -> Bool {
    guard y >= 0, y < height else { return false }
    let minX = max(0, x - 1)
    let maxX = min(width - 1, x + 1)
    for nx in minX...maxX {
      let i = y * width + nx
      if ((map[i / 4] >> ((i % 4) * 2)) & 1) != 0 { return true }
    }
    return false
  }

  private func hasHorizontalEdge(_ x: Int, _ y: Int) -> Bool {
    guard x >= 0, x < width else { return false }
    let minY = max(0, y - 1)
    let maxY = min(height - 1, y + 1)
    for ny in minY...maxY {
      let i = ny * width + x
      if ((map[i / 4] >> ((i % 4) * 2)) & 2) != 0 { return true }
    }
    return false
  }

  private func hasAnyEdge(_ x: Int, _ y: Int) -> Bool {
    let minX = max(0, x - 1)
    let maxX = min(width - 1, x + 1)
    let minY = max(0, y - 1)
    let maxY = min(height - 1, y + 1)
    for ny in minY...maxY {
      let row = ny * width
      for nx in minX...maxX {
        let i = row + nx
        if ((map[i / 4] >> ((i % 4) * 2)) & 3) != 0 { return true }
      }
    }
    return false
  }

  private func sideSupportVertical(
    x: Int, y0: Int, y1: Int, margin: Int, minRequired: Double = 0
  ) -> Double {
    guard y1 > y0 else { return 0 }
    let start = y0 + margin
    let end = y1 - margin
    guard end >= start else { return 0 }
    let span = end - start + 1
    let strideStep = span > 240 ? 2 : 1
    let totalSamples = (end - start) / strideStep + 1
    let maxMisses =
      minRequired > 0
      ? max(0, totalSamples - Int(ceil(Double(totalSamples) * minRequired))) : Int.max
    let checkGap = span >= 24
    let maxAllowedGap = max(6, min(Int((12 / step).rounded()), span / 6))
    var hits = 0
    var misses = 0
    var currentGap = 0
    var y = start
    while y <= end {
      if hasVerticalEdge(x, y) {
        hits += 1
        currentGap = 0
      } else {
        misses += 1
        if misses > maxMisses { return 0 }
        currentGap += strideStep
        if checkGap && currentGap > maxAllowedGap { return 0 }
      }
      y += strideStep
    }
    let overall = totalSamples > 0 ? Double(hits) / Double(totalSamples) : 0
    if minRequired > 0 && overall < minRequired { return 0 }
    if checkGap {
      let endWin = min(span / 3, max(10, Int((28 / step).rounded())))
      var startHits = 0
      var startTotal = 0
      for py in start...(start + endWin) {
        if hasVerticalEdge(x, py) { startHits += 1 }
        startTotal += 1
      }
      if Double(startHits) / Double(max(1, startTotal)) < 0.40 { return 0 }
      var endHits = 0
      var endTotal = 0
      for py in (end - endWin)...end {
        if hasVerticalEdge(x, py) { endHits += 1 }
        endTotal += 1
      }
      if Double(endHits) / Double(max(1, endTotal)) < 0.40 { return 0 }
    }
    return overall
  }

  private func sideSupportHorizontal(
    y: Int, x0: Int, x1: Int, margin: Int, minRequired: Double = 0
  ) -> Double {
    guard x1 > x0 else { return 0 }
    let start = x0 + margin
    let end = x1 - margin
    guard end >= start else { return 0 }
    let span = end - start + 1
    let strideStep = span > 240 ? 2 : 1
    let totalSamples = (end - start) / strideStep + 1
    let maxMisses =
      minRequired > 0
      ? max(0, totalSamples - Int(ceil(Double(totalSamples) * minRequired))) : Int.max
    let checkGap = span >= 24
    let maxAllowedGap = max(6, min(Int((12 / step).rounded()), span / 6))
    var hits = 0
    var misses = 0
    var currentGap = 0
    var x = start
    while x <= end {
      if hasHorizontalEdge(x, y) {
        hits += 1
        currentGap = 0
      } else {
        misses += 1
        if misses > maxMisses { return 0 }
        currentGap += strideStep
        if checkGap && currentGap > maxAllowedGap { return 0 }
      }
      x += strideStep
    }
    let overall = totalSamples > 0 ? Double(hits) / Double(totalSamples) : 0
    if minRequired > 0 && overall < minRequired { return 0 }
    if checkGap {
      let endWin = min(span / 3, max(10, Int((28 / step).rounded())))
      var startHits = 0
      var startTotal = 0
      for px in start...(start + endWin) {
        if hasHorizontalEdge(px, y) { startHits += 1 }
        startTotal += 1
      }
      if Double(startHits) / Double(max(1, startTotal)) < 0.40 { return 0 }
      var endHits = 0
      var endTotal = 0
      for px in (end - endWin)...end {
        if hasHorizontalEdge(px, y) { endHits += 1 }
        endTotal += 1
      }
      if Double(endHits) / Double(max(1, endTotal)) < 0.40 { return 0 }
    }
    return overall
  }

  private func cornerArcSupport(
    l: Int, r: Int, t: Int, b: Int, radius: Int,
    clipFlags: (l: Bool, r: Bool, t: Bool, b: Bool)
  ) -> Double {
    guard radius >= 4 else { return 0 }
    let angles = [20.0, 35.0, 45.0, 55.0, 70.0]
    var hits = 0
    var total = 0
    for (isRight, isBottom) in [(false, false), (true, false), (false, true), (true, true)] {
      if (isRight ? clipFlags.r : clipFlags.l) || (isBottom ? clipFlags.b : clipFlags.t) {
        continue
      }
      let cx = isRight ? r - radius : l + radius
      let cy = isBottom ? b - radius : t + radius
      let sx = isRight ? 1 : -1
      let sy = isBottom ? 1 : -1
      for deg in angles {
        let rad = deg * .pi / 180.0
        let px = cx + sx * Int((Double(radius) * cos(rad)).rounded())
        let py = cy + sy * Int((Double(radius) * sin(rad)).rounded())
        if hasAnyEdge(px, py) { hits += 1 }
        total += 1
      }
    }
    guard total >= 10 else { return 0 }
    return Double(hits) / Double(total)
  }

  private func semicircleCapSupport(
    cx: Int, cy: Int, radius: Int, dirX: Int, dirY: Int
  ) -> Double {
    guard radius >= 4 else { return 0 }
    var hits = 0
    var total = 0
    for deg in stride(from: -72.0, through: 72.0, by: 18.0) {
      let rad = deg * .pi / 180.0
      let px: Int
      let py: Int
      if dirX != 0 {
        px = cx + dirX * Int((Double(radius) * cos(rad)).rounded())
        py = cy + Int((Double(radius) * sin(rad)).rounded())
      } else {
        px = cx + Int((Double(radius) * sin(rad)).rounded())
        py = cy + dirY * Int((Double(radius) * cos(rad)).rounded())
      }
      if hasAnyEdge(px, py) { hits += 1 }
      total += 1
    }
    return total > 0 ? Double(hits) / Double(total) : 0
  }

  private func rectSupport(
    l: Int, r: Int, t: Int, b: Int,
    clipFlags: (l: Bool, r: Bool, t: Bool, b: Bool) = (false, false, false, false),
    allowThreeSides: Bool = false
  ) -> Double? {
    let w = r - l + 1
    let h = b - t + 1
    let minDim = min(w, h)

    func vertSup(_ x: Int, margin: Int, minRequired: Double = 0) -> Double {
      if !allowThreeSides {
        return sideSupportVertical(x: x, y0: t, y1: b, margin: margin, minRequired: minRequired)
      }
      return max(
        sideSupportVertical(
          x: max(0, x - 1), y0: t, y1: b, margin: margin, minRequired: minRequired),
        max(
          sideSupportVertical(x: x, y0: t, y1: b, margin: margin, minRequired: minRequired),
          sideSupportVertical(
            x: min(width - 1, x + 1), y0: t, y1: b, margin: margin, minRequired: minRequired)))
    }

    func horizSup(_ y: Int, margin: Int, minRequired: Double = 0) -> Double {
      if !allowThreeSides {
        return sideSupportHorizontal(y: y, x0: l, x1: r, margin: margin, minRequired: minRequired)
      }
      return max(
        sideSupportHorizontal(
          y: max(0, y - 1), x0: l, x1: r, margin: margin, minRequired: minRequired),
        max(
          sideSupportHorizontal(y: y, x0: l, x1: r, margin: margin, minRequired: minRequired),
          sideSupportHorizontal(
            y: min(height - 1, y + 1), x0: l, x1: r, margin: margin, minRequired: minRequired)))
    }

    let clipCount =
      (clipFlags.l ? 1 : 0) + (clipFlags.r ? 1 : 0) + (clipFlags.t ? 1 : 0)
      + (clipFlags.b ? 1 : 0)
    let oppositeClip = (clipFlags.l && clipFlags.r) || (clipFlags.t && clipFlags.b)

    // Path A: standard / moderate rounded rectangles.
    let marginA = min(minDim / 4, max(8, Int((24 / step).rounded())))
    if allowThreeSides {
      let lSupA = clipFlags.l ? 0.72 : vertSup(l, margin: marginA)
      let rSupA = clipFlags.r ? 0.72 : vertSup(r, margin: marginA)
      let tSupA = clipFlags.t ? 0.72 : horizSup(t, margin: marginA)
      let bSupA = clipFlags.b ? 0.72 : horizSup(b, margin: marginA)
      let sidesA = [lSupA, rSupA, tSupA, bSupA]
      let avgA = (lSupA + rSupA + tSupA + bSupA) / 4.0
      if sidesA.filter({ $0 >= 0.50 }).count >= 3 && avgA >= 0.55 { return avgA }
    } else {
      let minSide =
        clipCount >= 3 ? 0.85 : (oppositeClip ? 0.75 : (clipCount > 0 ? 0.65 : 0.50))
      let lSupA = clipFlags.l ? 0.72 : vertSup(l, margin: marginA, minRequired: minSide)
      if clipFlags.l || lSupA >= minSide {
        let rSupA = clipFlags.r ? 0.72 : vertSup(r, margin: marginA, minRequired: minSide)
        if clipFlags.r || rSupA >= minSide {
          let tSupA = clipFlags.t ? 0.72 : horizSup(t, margin: marginA, minRequired: minSide)
          if clipFlags.t || tSupA >= minSide {
            let bSupA = clipFlags.b ? 0.72 : horizSup(b, margin: marginA, minRequired: minSide)
            if clipFlags.b || bSupA >= minSide {
              let internalMaxA = max(
                clipFlags.l ? 0 : lSupA,
                max(
                  clipFlags.r ? 0 : rSupA, max(clipFlags.t ? 0 : tSupA, clipFlags.b ? 0 : bSupA)))
              let avgA = (lSupA + rSupA + tSupA + bSupA) / 4.0
              if internalMaxA >= 0.60 && avgA >= 0.65 { return avgA }
            }
          }
        }
      }
    }

    // Path B: large rounded-corner cards & widgets (e.g. 16-32pt corner radius).
    if minDim >= 28 && (allowThreeSides || clipCount <= 1) {
      let marginB = minDim / 3
      var passedSides: (l: Double, r: Double, t: Double, b: Double)?
      if allowThreeSides {
        let lSupB = clipFlags.l ? 0.72 : vertSup(l, margin: marginB)
        let rSupB = clipFlags.r ? 0.72 : vertSup(r, margin: marginB)
        let tSupB = clipFlags.t ? 0.72 : horizSup(t, margin: marginB)
        let bSupB = clipFlags.b ? 0.72 : horizSup(b, margin: marginB)
        if [lSupB, rSupB, tSupB, bSupB].filter({ $0 >= 0.60 }).count >= 3 {
          passedSides = (lSupB, rSupB, tSupB, bSupB)
        }
      } else {
        let lSupB = clipFlags.l ? 0.72 : vertSup(l, margin: marginB, minRequired: 0.62)
        if lSupB >= 0.62 {
          let rSupB = clipFlags.r ? 0.72 : vertSup(r, margin: marginB, minRequired: 0.62)
          if rSupB >= 0.62 {
            let tSupB = clipFlags.t ? 0.72 : horizSup(t, margin: marginB, minRequired: 0.62)
            if tSupB >= 0.62 {
              let bSupB = clipFlags.b ? 0.72 : horizSup(b, margin: marginB, minRequired: 0.62)
              if bSupB >= 0.62 {
                passedSides = (lSupB, rSupB, tSupB, bSupB)
              }
            }
          }
        }
      }
      if let sides = passedSides {
        let internalMaxB = max(
          clipFlags.l ? 0 : sides.l,
          max(clipFlags.r ? 0 : sides.r, max(clipFlags.t ? 0 : sides.t, clipFlags.b ? 0 : sides.b)))
        if internalMaxB >= 0.65 {
          let radii = [minDim / 5, minDim / 4, minDim / 3, (minDim * 2) / 5]
          let bestArc =
            radii.map {
              cornerArcSupport(l: l, r: r, t: t, b: b, radius: $0, clipFlags: clipFlags)
            }.max() ?? 0
          if bestArc >= 0.70 {
            let avgB = (sides.l + sides.r + sides.t + sides.b) / 4.0
            return (avgB + bestArc) / 2.0
          }
        }
      }
    }

    // Path C: horizontal or vertical pill / capsule controls.
    let minPillSpan = max(6, Int((12 / step).rounded()))
    if w >= Int(Double(h) * 1.25) && h >= minPillSpan && (allowThreeSides || clipCount <= 1)
      && !(clipFlags.t && clipFlags.b)
    {
      let radius = h / 2
      let flatMargin = w > 2 * (radius + 2) + 4 ? radius + 2 : radius
      let tSup = clipFlags.t ? 0.72 : horizSup(t, margin: flatMargin, minRequired: 0.65)
      if tSup >= 0.65 {
        let bSup = clipFlags.b ? 0.72 : horizSup(b, margin: flatMargin, minRequired: 0.65)
        if bSup >= 0.65 {
          let cy = (t + b) / 2
          let leftCap =
            clipFlags.l
            ? 0.72
            : semicircleCapSupport(cx: l + radius, cy: cy, radius: radius, dirX: -1, dirY: 0)
          if leftCap >= 0.65 {
            let rightCap =
              clipFlags.r
              ? 0.72
              : semicircleCapSupport(cx: r - radius, cy: cy, radius: radius, dirX: 1, dirY: 0)
            let avg = (tSup + bSup + leftCap + rightCap) / 4.0
            if rightCap >= 0.65 && avg >= 0.70 { return avg }
          }
        }
      }
    }

    if h >= Int(Double(w) * 1.25) && w >= minPillSpan && (allowThreeSides || clipCount <= 1)
      && !(clipFlags.l && clipFlags.r)
    {
      let radius = w / 2
      let flatMargin = h > 2 * (radius + 2) + 4 ? radius + 2 : radius
      let lSup = clipFlags.l ? 0.72 : vertSup(l, margin: flatMargin, minRequired: 0.65)
      if lSup >= 0.65 {
        let rSup = clipFlags.r ? 0.72 : vertSup(r, margin: flatMargin, minRequired: 0.65)
        if rSup >= 0.65 {
          let cx = (l + r) / 2
          let topCap =
            clipFlags.t
            ? 0.72
            : semicircleCapSupport(cx: cx, cy: t + radius, radius: radius, dirX: 0, dirY: -1)
          if topCap >= 0.65 {
            let bottomCap =
              clipFlags.b
              ? 0.72
              : semicircleCapSupport(cx: cx, cy: b - radius, radius: radius, dirX: 0, dirY: 1)
            let avg = (lSup + rSup + topCap + bottomCap) / 4.0
            if bottomCap >= 0.65 && avg >= 0.70 { return avg }
          }
        }
      }
    }

    return nil
  }

  // A window on a different display can produce CGRect.null, whose origin is infinite.
  // Bound coordinates in pixel space before converting to integer sample indices.
  private func gridBounds(for rect: CGRect) -> (l: Int, r: Int, t: Int, b: Int)? {
    guard !rect.isEmpty, !rect.isInfinite, rect.minX.isFinite, rect.maxX.isFinite,
      rect.minY.isFinite, rect.maxY.isFinite
    else { return nil }
    let bounds = CGRect(x: 0, y: 0, width: CGFloat(width) * step, height: CGFloat(height) * step)
    let rect = rect.intersection(bounds)
    guard !rect.isEmpty else { return nil }
    let l = min(width - 1, max(0, Int((rect.minX / step).rounded())))
    let r = min(width - 1, max(0, Int((rect.maxX / step).rounded()) - 1))
    let b = min(height - 1, max(0, height - 1 - Int((rect.minY / step).rounded())))
    let t = min(height - 1, max(0, height - 1 - (Int((rect.maxY / step).rounded()) - 1)))
    return (l, r, t, b)
  }

  func compactControls(in boxes: [CGRect], window: CGRect, scale: CGFloat) -> [CGRect] {
    guard scale > 0, step > 0 else { return [] }
    let minGridW = min(14, max(6, Int((14 * scale / step).rounded(.down))))
    let minGridH = min(10, max(5, Int((10 * scale / step).rounded(.down))))
    // Require actual edges on all sides. A large pane clipped to a window edge
    // can otherwise look like an input field. Keep labels and dividers out.
    return boxes.filter { rect in
      guard window.contains(rect),
        (17...52).contains(rect.height / scale),
        (18...520).contains(rect.width / scale),
        rect.width >= rect.height * 0.8, rect.width <= rect.height * 20,
        let (l, r, t, b) = gridBounds(for: rect), r - l >= minGridW, b - t >= minGridH,
        let score = rectSupport(l: l, r: r, t: t, b: b)
      else { return false }
      return score >= 0.78
    }
  }

  /// Checks whether a rectangle (in image pixel coordinates) aligns with continuous visual borders.
  func hasEdgeSupport(for rect: CGRect) -> Bool {
    guard width > 8, height > 8, step > 0, let (l, r, t, b) = gridBounds(for: rect) else {
      return false
    }
    guard r - l >= 14, b - t >= 10 else { return false }
    return rectSupport(l: l, r: r, t: t, b: b, allowThreeSides: true) != nil
  }

  /// Finds up to 4 continuous bordered visual boxes around `point` (optionally clipped to a window rect).
  func boxes(_ point: CGPoint, in clip: CGRect? = nil) -> [CGRect] {
    guard width > 8, height > 8, step > 0,
      point.x >= 0, point.x < CGFloat(width) * step,
      point.y >= 0, point.y < CGFloat(height) * step
    else { return [] }
    let gx = Int(point.x / step)
    let gy = height - 1 - Int(point.y / step)

    let clipMinX: Int
    let clipMaxX: Int
    let clipMinY: Int
    let clipMaxY: Int
    if let clip {
      guard let limits = gridBounds(for: clip) else { return [] }
      (clipMinX, clipMaxX, clipMinY, clipMaxY) = limits
    } else {
      clipMinX = 0
      clipMaxX = width - 1
      clipMinY = 0
      clipMaxY = height - 1
    }

    guard gx >= clipMinX + 5, gy >= clipMinY + 5, gx <= clipMaxX - 5, gy <= clipMaxY - 5 else {
      return []
    }

    func measureRun(x: Int, y: Int, dx: Int, dy: Int) -> Int {
      let stepX = dy == 0 ? 0 : 1
      let stepY = dx == 0 ? 0 : 1
      func trace(_ dir: Int) -> Int {
        var len = 0
        var gaps = 0
        var d = 1
        while d <= 240 {
          let inc = d < 16 ? 1 : 2
          let nx = x + stepX * d * dir
          let ny = y + stepY * d * dir
          guard nx >= 0, nx < width, ny >= 0, ny < height else { break }
          let hit = dx == 0 ? hasHorizontalEdge(nx, ny) : hasVerticalEdge(nx, ny)
          if hit {
            len = d
            gaps = 0
          } else {
            gaps += inc
            if gaps > 2 { break }
          }
          d += inc
        }
        return len
      }
      return 1 + trace(1) + trace(-1)
    }

    let minGap = max(5, Int((6 / step).rounded()))
    func scanAll(
      fromX: Int, fromY: Int, dx: Int, dy: Int, clipLimit: Int?,
      curveTolerant: Bool = false
    ) -> [(coord: Int, isClip: Bool)] {
      var rawHits = [(coord: Int, runLen: Int, dist: Int)]()
      var a = fromX + dx * 2
      var b = fromY + dy * 2
      let lowerX = max(1, clipMinX)
      let upperX = min(width - 2, clipMaxX)
      let lowerY = max(1, clipMinY)
      let upperY = min(height - 2, clipMaxY)
      let minRun = max(5, Int((12 / step).rounded()))
      let originCoord = dx == 0 ? fromY : fromX
      while a >= lowerX && b >= lowerY && a <= upperX && b <= upperY {
        if curveTolerant {
          var score = 0
          for k in -4...4 {
            let sx = a + k * dy
            let sy = b + k * dx
            guard sx >= 0, sx < width, sy >= 0, sy < height else { continue }
            if dx == 0 ? hasHorizontalEdge(sx, sy) : hasVerticalEdge(sx, sy) { score += 1 }
          }
          if score >= 6 {
            let coord = dx == 0 ? b : a
            let dist = abs(coord - originCoord)
            if let last = rawHits.last, abs(coord - last.coord) < minGap {
              // Skip duplicate hit on thick curve stroke.
            } else {
              rawHits.append((coord, minRun, dist))
              if rawHits.count >= 2 { break }
            }
          }
        } else {
          var score = 0
          for k in -2...2 {
            let sx = a + k * dy
            let sy = b + k * dx
            guard sx >= 0, sx < width, sy >= 0, sy < height else { continue }
            let i = sy * width + sx
            let flags = map[i / 4] >> ((i % 4) * 2)
            if (flags & (dx == 0 ? 2 : 1)) != 0 { score += 1 }
          }
          if score >= 3 {
            let coord = dx == 0 ? b : a
            if let last = rawHits.last, abs(coord - last.coord) <= 1, last.runLen >= 200 {
              // Adjacent pixel of an already-measured long border; skip redundant run-length trace.
            } else {
              let runLen = measureRun(x: a, y: b, dx: dx, dy: dy)
              if runLen >= minRun {
                let dist = abs(coord - originCoord)
                if let last = rawHits.last, abs(coord - last.coord) < minGap {
                  if runLen > last.runLen {
                    rawHits[rawHits.count - 1] = (coord, runLen, dist)
                  }
                } else {
                  rawHits.append((coord, runLen, dist))
                }
              }
            }
          }
        }
        a += dx
        b += dy
      }

      var selected = [(coord: Int, runLen: Int, dist: Int)]()
      let nearThreshold = max(8, Int((18 / step).rounded()))
      if let nearest = rawHits.first(where: { $0.runLen >= nearThreshold }) {
        selected.append(nearest)
      }
      let byRun = rawHits.sorted {
        if $0.runLen != $1.runLen { return $0.runLen > $1.runLen }
        return $0.dist < $1.dist
      }
      for item in byRun {
        if selected.count >= 5 { break }
        if selected.contains(where: { $0.coord == item.coord }) { continue }
        selected.append(item)
      }

      var hits: [(coord: Int, isClip: Bool)] = selected.map { ($0.coord, false) }
      if let clipLimit {
        let alreadyNear = hits.contains { abs($0.coord - clipLimit) <= 2 }
        if !alreadyNear {
          hits.append((clipLimit, true))
        }
      }
      return hits
    }

    func scanWithCurveFallback(
      dx: Int, dy: Int, clipLimit: Int?
    ) -> [(coord: Int, isClip: Bool)] {
      let exact = scanAll(
        fromX: gx, fromY: gy, dx: dx, dy: dy, clipLimit: clipLimit, curveTolerant: false)
      if exact.contains(where: { !$0.isClip }) { return exact }
      return scanAll(
        fromX: gx, fromY: gy, dx: dx, dy: dy, clipLimit: clipLimit, curveTolerant: true)
    }

    func mergeCandidates(
      into list: inout [(coord: Int, isClip: Bool)],
      from extra: [(coord: Int, isClip: Bool)]
    ) {
      for item in extra where !item.isClip {
        if list.contains(where: { abs($0.coord - item.coord) <= 1 }) { continue }
        list.append(item)
        if list.count >= 6 { break }
      }
    }

    var lefts = scanWithCurveFallback(dx: -1, dy: 0, clipLimit: clip != nil ? clipMinX : nil)
    var rights = scanWithCurveFallback(dx: 1, dy: 0, clipLimit: clip != nil ? clipMaxX : nil)
    var tops = scanWithCurveFallback(dx: 0, dy: -1, clipLimit: clip != nil ? clipMinY : nil)
    var bottoms = scanWithCurveFallback(dx: 0, dy: 1, clipLimit: clip != nil ? clipMaxY : nil)

    // Midline refinement: when the pointer hovers near a rounded corner or inside a pill cap,
    // re-scan from the box's vertical/horizontal center to find the true outer straight borders.
    let initialTops = Array(tops.prefix(2))
    let initialBottoms = Array(bottoms.prefix(2))
    let initialLefts = Array(lefts.prefix(2))
    let initialRights = Array(rights.prefix(2))

    let minBoxSpanW = max(6, Int((14 / step).rounded()))
    let minBoxSpanH = max(4, Int((10 / step).rounded()))
    var probedMidYs = [Int]()
    for t in initialTops where t.coord < gy {
      if probedMidYs.count >= 2 { break }
      for b in initialBottoms where b.coord > gy && b.coord - t.coord > minBoxSpanH {
        if probedMidYs.count >= 2 { break }
        let midY = (t.coord + b.coord) / 2
        guard abs(midY - gy) >= 3, !probedMidYs.contains(where: { abs($0 - midY) <= 2 }) else {
          continue
        }
        probedMidYs.append(midY)
        mergeCandidates(
          into: &lefts, from: scanAll(fromX: gx, fromY: midY, dx: -1, dy: 0, clipLimit: nil))
        mergeCandidates(
          into: &rights, from: scanAll(fromX: gx, fromY: midY, dx: 1, dy: 0, clipLimit: nil))
      }
    }

    var probedMidXs = [Int]()
    for l in initialLefts where l.coord < gx {
      if probedMidXs.count >= 2 { break }
      for r in initialRights where r.coord > gx && r.coord - l.coord > minBoxSpanW {
        if probedMidXs.count >= 2 { break }
        let midX = (l.coord + r.coord) / 2
        guard abs(midX - gx) >= 3, !probedMidXs.contains(where: { abs($0 - midX) <= 2 }) else {
          continue
        }
        probedMidXs.append(midX)
        mergeCandidates(
          into: &tops, from: scanAll(fromX: midX, fromY: gy, dx: 0, dy: -1, clipLimit: nil))
        mergeCandidates(
          into: &bottoms, from: scanAll(fromX: midX, fromY: gy, dx: 0, dy: 1, clipLimit: nil))
      }
    }

    struct Candidate {
      let rect: CGRect
      let area: CGFloat
      let avgSupport: Double
      let clipCount: Int
    }
    var valid = [Candidate]()

    for l in lefts where l.coord < gx {
      for r in rights where r.coord > gx && r.coord - l.coord > minBoxSpanW {
        for t in tops where t.coord < gy {
          for b in bottoms where b.coord > gy && b.coord - t.coord > minBoxSpanH {
            if l.isClip && r.isClip && t.isClip && b.isClip { continue }
            guard
              let avg = rectSupport(
                l: l.coord, r: r.coord, t: t.coord, b: b.coord,
                clipFlags: (l.isClip, r.isClip, t.isClip, b.isClip))
            else { continue }

            let clips = (l.isClip ? 1 : 0) + (r.isClip ? 1 : 0) + (t.isClip ? 1 : 0) + (b.isClip ? 1 : 0)
            let pixelRect = CGRect(
              x: l.coord, y: height - 1 - b.coord, width: r.coord - l.coord + 1,
              height: b.coord - t.coord + 1
            ).applying(CGAffineTransform(scaleX: step, y: step))
            valid.append(
              Candidate(
                rect: pixelRect, area: pixelRect.width * pixelRect.height, avgSupport: avg,
                clipCount: clips))
          }
        }
      }
    }

    valid.sort {
      if abs($0.area - $1.area) > 1 { return $0.area < $1.area }
      if $0.clipCount != $1.clipCount { return $0.clipCount < $1.clipCount }
      return $0.avgSupport > $1.avgSupport
    }

    let dedupTol = max(6, 6 * step)
    var result = [CGRect]()
    for c in valid {
      if result.contains(where: { RegionDetector.nearlyEqual($0, c.rect, tolerance: dedupTol) }) {
        continue
      }
      result.append(c.rect)
      if result.count == 4 { break }
    }
    return result
  }

  func box(_ point: CGPoint) -> CGRect? {
    boxes(point, in: nil).first
  }
}

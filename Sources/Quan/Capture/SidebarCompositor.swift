import CoreGraphics
import Foundation

extension VerticalStitcher {
  private struct SidebarRegion {
    let x: Int
    let width: Int
    let cutY: Int
    let cropEdge: Int
  }

  /// Suggested default selection rect in pixel coordinates when stationary sidebars were
  /// detected, auto-trimming the sidebar while keeping the cleanly composited full image
  /// editable if the user wants to expand the crop handles back to the full window.
  func contentSelection() -> CGRect? {
    let regions = stationarySidebars()
    guard !regions.isEmpty else { return nil }
    var cropLeft = 0
    var cropRight = width
    for r in regions {
      if r.x == 0 {
        cropLeft = max(cropLeft, r.cropEdge)
      } else {
        cropRight = min(cropRight, r.cropEdge)
      }
    }
    guard cropRight - cropLeft >= max(64, width / 3),
      cropLeft > 0 || cropRight < width
    else { return nil }
    return CGRect(x: cropLeft, y: 0, width: cropRight - cropLeft, height: height)
  }

  private func stationarySidebars() -> [SidebarRegion] {
    let frameH = firstImage.height
    guard !stepMargins.isEmpty, height > frameH, frameH >= 48 else { return [] }
    let minWidth = max(24, width / 25)
    let maxWidth = width * 55 / 100

    // Tolerate transient hover/vibrancy glitches on up to 2 transitions (enter + exit)
    // when the majority (>= 60%) of transitions agree on a stationary sidebar width.
    let sortedLeft = stepMargins.map(\.left).sorted()
    let leftDrop = min(2, sortedLeft.count / 3)
    let leftEnd: Int
    if sortedLeft.count >= 3, sortedLeft[0] < minWidth / 2, sortedLeft[leftDrop] >= minWidth {
      leftEnd = sortedLeft[leftDrop]
    } else {
      leftEnd = sortedLeft.first ?? 0
    }

    let sortedRight = stepMargins.map(\.right).sorted()
    let rightDrop = min(2, sortedRight.count / 3)
    let rightStart: Int
    if sortedRight.count >= 3,
      width - sortedRight[sortedRight.count - 1] < minWidth / 2,
      width - sortedRight[sortedRight.count - 1 - rightDrop] >= minWidth
    {
      rightStart = sortedRight[sortedRight.count - 1 - rightDrop]
    } else {
      rightStart = sortedRight.last ?? width
    }

    let yLo = max(12, min(frameH / 2, stepMargins.map(\.bandTop).max() ?? (frameH / 5)))
    let yHi = min(
      frameH - 12, max(yLo + 16, stepMargins.map(\.bandBottom).min() ?? (frameH * 9 / 10)))
    guard yHi > yLo + 8 else { return [] }

    var regions = [SidebarRegion]()
    if leftEnd >= minWidth && leftEnd <= maxWidth,
      let info = Self.analyzeSidebar(
        first: firstImage, last: tail.image, xRange: 0..<leftEnd, yRange: yLo..<yHi,
        innerEdgeOnRight: true, minSidebarWidth: minWidth)
    {
      regions.append(
        SidebarRegion(x: 0, width: leftEnd, cutY: info.cutY, cropEdge: info.cropEdge))
    }
    let rightWidth = width - rightStart
    if rightWidth >= minWidth && rightWidth <= maxWidth,
      let info = Self.analyzeSidebar(
        first: firstImage, last: tail.image, xRange: rightStart..<width, yRange: yLo..<yHi,
        innerEdgeOnRight: false, minSidebarWidth: minWidth)
    {
      regions.append(
        SidebarRegion(x: rightStart, width: rightWidth, cutY: info.cutY, cropEdge: info.cropEdge))
    }
    return regions
  }

  /// Renders stationary left/right sidebars once (top from first frame, clean background
  /// row extended across the middle, bottom from last frame) instead of repeating sidebar
  /// items on every stitched strip.
  func compositeSidebars(
    into c: CGContext, outWidth: Int, outHeight: Int, windowStart: Int, visibleHeight: Int
  ) {
    let regions = stationarySidebars()
    guard !regions.isEmpty else { return }
    let frameH = firstImage.height
    let windowEnd = windowStart + visibleHeight
    let prevInterp = c.interpolationQuality
    c.saveGState()
    c.setBlendMode(.copy)
    defer {
      c.restoreGState()
      c.interpolationQuality = prevInterp
    }

    func drawSpan(
      _ source: CGImage, cropRect: CGRect, docStart: Int, docEnd: Int,
      interp: CGInterpolationQuality
    ) {
      let clippedStart = max(windowStart, docStart)
      let clippedEnd = min(windowEnd, docEnd)
      guard clippedEnd > clippedStart, docEnd > docStart else { return }
      let effectiveCrop: CGRect
      if cropRect.height > 1 && (clippedStart > docStart || clippedEnd < docEnd) {
        let topTrim = CGFloat(clippedStart - docStart) * cropRect.height / CGFloat(docEnd - docStart)
        let kept = CGFloat(clippedEnd - clippedStart) * cropRect.height / CGFloat(docEnd - docStart)
        effectiveCrop = CGRect(
          x: cropRect.minX, y: floor(cropRect.minY + topTrim), width: cropRect.width,
          height: max(1, ceil(kept)))
      } else {
        effectiveCrop = cropRect
      }
      guard let piece = source.cropping(to: effectiveCrop) else { return }
      let relTop = clippedStart - windowStart
      let relBottom = clippedEnd - windowStart
      let drawTop = outHeight - relTop * outHeight / visibleHeight
      let drawBottom = outHeight - relBottom * outHeight / visibleHeight
      let drawX = Int(cropRect.minX) * outWidth / width
      let drawMaxX = Int(cropRect.maxX) * outWidth / width
      guard drawTop > drawBottom, drawMaxX > drawX else { return }
      c.interpolationQuality = interp
      c.draw(
        piece,
        in: CGRect(x: drawX, y: drawBottom, width: drawMaxX - drawX, height: drawTop - drawBottom))
    }

    for r in regions {
      let bottomHeight = frameH - r.cutY
      let bottomDocStart = height - bottomHeight
      if r.cutY > 0 {
        drawSpan(
          firstImage, cropRect: CGRect(x: r.x, y: 0, width: r.width, height: r.cutY),
          docStart: 0, docEnd: r.cutY, interp: .high)
      }
      if bottomDocStart > r.cutY {
        drawSpan(
          firstImage, cropRect: CGRect(x: r.x, y: r.cutY, width: r.width, height: 1),
          docStart: r.cutY, docEnd: bottomDocStart, interp: .none)
      }
      if bottomHeight > 0 {
        drawSpan(
          tail.image, cropRect: CGRect(x: r.x, y: r.cutY, width: r.width, height: bottomHeight),
          docStart: bottomDocStart, docEnd: height, interp: .high)
      }
    }
  }

  /// Provides direct 32bpp 8bpc pixel access, with a safe bitmap conversion fallback for
  /// wide-gamut/HDR images so sidebar detection never silently skips on non-8bpc displays.
  private static func withPixelBuffers<T>(
    _ a: CGImage, _ b: CGImage,
    _ body: (UnsafePointer<UInt8>, Int, Int, UnsafePointer<UInt8>, Int, Int) -> T?
  ) -> T? {
    func normalize(_ img: CGImage) -> CGImage? {
      if img.bitsPerPixel == 32 && img.bitsPerComponent == 8 && img.dataProvider?.data != nil {
        return img
      }
      guard let c = RenderPipeline.bitmap(img.width, img.height) else { return nil }
      c.draw(img, in: img.pixelBounds)
      return c.makeImage()
    }
    guard let na = normalize(a), let nb = normalize(b),
      let dataA = na.dataProvider?.data, let dataB = nb.dataProvider?.data
    else { return nil }
    return withExtendedLifetime((dataA, dataB)) {
      guard let ptrA = CFDataGetBytePtr(dataA), let ptrB = CFDataGetBytePtr(dataB) else {
        return nil
      }
      return body(
        ptrA, na.bytesPerRow, CFDataGetLength(dataA),
        ptrB, nb.bytesPerRow, CFDataGetLength(dataB))
    }
  }

  /// Detects contiguous full-resolution pixel columns on the left/right edges that did not
  /// change across the scrolling band between `prev` and `next`.
  static func detectStationaryMargins(
    _ prev: CGImage, _ next: CGImage, bandTop: Int, bandEnd: Int
  ) -> (left: Int, right: Int) {
    let w = prev.width
    let h = prev.height
    guard w == next.width, h == next.height, bandEnd > bandTop + 8 else { return (0, w) }

    return withPixelBuffers(prev, next) { ptrA, bprA, lenA, ptrB, bprB, lenB in
      let yStep = max(1, (bandEnd - bandTop) / 48)
      var hits = [Int](repeating: 0, count: w)
      var sampledRows = 0
      for y in Swift.stride(from: bandTop, to: bandEnd, by: yStep) {
        let rowA = y * bprA
        let rowB = y * bprB
        guard rowA + w * 4 <= lenA, rowB + w * 4 <= lenB else { continue }
        sampledRows += 1
        for x in 0..<w {
          let ia = rowA + x * 4
          let ib = rowB + x * 4
          let d0 = abs(Int(ptrA[ia]) - Int(ptrB[ib]))
          let d1 = abs(Int(ptrA[ia + 1]) - Int(ptrB[ib + 1]))
          let d2 = abs(Int(ptrA[ia + 2]) - Int(ptrB[ib + 2]))
          if max(d0, max(d1, d2)) > 10 { hits[x] += 1 }
        }
      }
      // Require genuine vertical scrolling activity (ignores 1-2 row hover/badge flickers)
      // and skip outer window-corner/border shadow pixels.
      let hitThreshold = max(2, min(4, sampledRows / 14))
      let outerPad = min(6, w / 100)
      var left = outerPad
      while left < w && hits[left] < hitThreshold { left += 1 }
      let leftResult = left <= outerPad ? 0 : max(0, left - 2)

      var right = w - outerPad
      while right > leftResult && hits[right - 1] < hitThreshold { right -= 1 }
      let rightResult = right >= w - outerPad ? w : min(w, right + 2)
      return (leftResult, rightResult)
    } ?? (0, w)
  }

  /// Analyzes a stationary margin to verify it is a real textured sidebar (not a blank page
  /// margin), locates the cleanest horizontal row `cutY` for seamless vertical extension,
  /// and locates the exact divider / content boundary `cropEdge` for default auto-cropping.
  private static func analyzeSidebar(
    first: CGImage, last: CGImage, xRange: Range<Int>, yRange: Range<Int>,
    innerEdgeOnRight: Bool, minSidebarWidth: Int
  ) -> (cutY: Int, cropEdge: Int)? {
    let w = first.width
    let h = first.height
    guard w == last.width, h == last.height,
      xRange.count >= 16, yRange.count >= 12
    else { return nil }

    return withPixelBuffers(first, last) { ptrA, bprA, lenA, ptrB, bprB, lenB -> (Int, Int)? in
      let xLo = xRange.lowerBound
      let xHi = xRange.upperBound
      let edgeLo = innerEdgeOnRight ? xLo : min(xHi, xLo + 4)
      let edgeHi = innerEdgeOnRight ? max(xLo, xHi - 4) : xHi
      let xStep = max(1, xRange.count / 96)

      let yStart = max(2, yRange.lowerBound)
      let yEnd = min(h - 2, yRange.upperBound)
      guard yEnd > yStart else { return nil }

      var scores = [(y: Int, score: Int)]()
      scores.reserveCapacity(yEnd - yStart)
      var minScore = Int.max

      for y in yStart..<yEnd {
        let rCur = y * bprA
        let rPrev = (y - 2) * bprA
        let rNext = (y + 2) * bprA
        let rLast = y * bprB
        guard rNext + xHi * 4 <= lenA, rLast + xHi * 4 <= lenB else { continue }

        var vDiff = 0
        var crossDiff = 0
        var hEdges = 0
        var samples = 0
        var prevR = -1
        var prevG = -1
        var prevB = -1
        for x in Swift.stride(from: xLo, to: xHi, by: xStep) {
          let i = rCur + x * 4
          let cR = Int(ptrA[i])
          let cG = Int(ptrA[i + 1])
          let cB = Int(ptrA[i + 2])

          let ip = rPrev + x * 4
          let inx = rNext + x * 4
          let dv1 = max(
            abs(cR - Int(ptrA[ip])),
            max(abs(cG - Int(ptrA[ip + 1])), abs(cB - Int(ptrA[ip + 2]))))
          let dv2 = max(
            abs(cR - Int(ptrA[inx])),
            max(abs(cG - Int(ptrA[inx + 1])), abs(cB - Int(ptrA[inx + 2]))))
          vDiff += min(64, max(dv1, dv2))

          let il = rLast + x * 4
          let dc = max(
            abs(cR - Int(ptrB[il])),
            max(abs(cG - Int(ptrB[il + 1])), abs(cB - Int(ptrB[il + 2]))))
          crossDiff += min(64, dc)

          if x >= edgeLo && x < edgeHi {
            if prevR >= 0 {
              let dh = max(abs(cR - prevR), max(abs(cG - prevG), abs(cB - prevB)))
              if dh > 12 { hEdges += 1 }
            }
            prevR = cR
            prevG = cG
            prevB = cB
          }
          samples += 1
        }
        guard samples > 0 else { continue }
        let meanV = vDiff * 4 / samples
        let meanCross = crossDiff * 4 / samples
        let score = meanV + meanCross + hEdges * 3
        if score < minScore { minScore = score }
        scores.append((y, score))
      }
      guard !scores.isEmpty else { return nil }

      guard let cutY = scores.last(where: { $0.score <= minScore + 4 })?.y else { return nil }

      // Verify the sidebar contains real UI texture (even thin light-mode fonts like Codex)
      // rather than being a uniform blank page margin.
      let cutRow = cutY * bprA
      let texStart = max(8, min(yStart, h / 12))
      let texEnd = min(h - 8, max(yEnd, h * 11 / 12))
      let checkStep = max(1, (texEnd - texStart) / 200)
      var texturedRows = 0
      for y in Swift.stride(from: texStart, to: texEnd, by: checkStep) {
        let r = y * bprA
        guard r + xHi * 4 <= lenA else { continue }
        var contrastPixels = 0
        for x in Swift.stride(from: xLo, to: xHi, by: xStep) {
          let ia = r + x * 4
          let ic = cutRow + x * 4
          let d = max(
            abs(Int(ptrA[ia]) - Int(ptrA[ic])),
            max(
              abs(Int(ptrA[ia + 1]) - Int(ptrA[ic + 1])),
              abs(Int(ptrA[ia + 2]) - Int(ptrA[ic + 2]))))
          if d > 18 { contrastPixels += 1 }
        }
        if contrastPixels >= 2 { texturedRows += 1 }
      }
      guard texturedRows >= 4 else { return nil }

      // Find a persistent vertical pane divider / background-color step inside or right at
      // the sidebar boundary (e.g. Codex's #F9F9F9 -> #FFFFFF transition or 1px divider line)
      // so default auto-crop cleanly preserves the content pane's symmetric gutter & title.
      let divRows: [Int] = Array(
        Swift.stride(from: yStart, to: yEnd, by: max(1, (yEnd - yStart) / 28)))
      let minVotes = max(4, divRows.count * 70 / 100)
      var dividerX: Int?
      let scanLo =
        innerEdgeOnRight ? min(w - 4, xLo + minSidebarWidth) : max(4, xLo - 4)
      let scanHi =
        innerEdgeOnRight ? min(w - 4, xHi + 4) : max(scanLo, xHi - minSidebarWidth)
      if scanHi > scanLo {
        let candidates =
          innerEdgeOnRight ? Array((scanLo..<scanHi).reversed()) : Array(scanLo..<scanHi)
        for x in candidates {
          var stepVotes = 0
          var consistentLeft = 0
          var consistentRight = 0
          var refL = (-1, -1, -1)
          var refR = (-1, -1, -1)
          for y in divRows {
            let r = y * bprA
            guard r + (x + 3) * 4 < lenA, x >= 3 else { continue }
            let il = r + (x - 3) * 4
            let ir = r + (x + 3) * 4
            let lR = Int(ptrA[il]), lG = Int(ptrA[il + 1]), lB = Int(ptrA[il + 2])
            let rR = Int(ptrA[ir]), rG = Int(ptrA[ir + 1]), rB = Int(ptrA[ir + 2])
            let step = max(abs(lR - rR), max(abs(lG - rG), abs(lB - rB)))
            if step >= 5 {
              stepVotes += 1
              if refL.0 < 0 {
                refL = (lR, lG, lB)
                refR = (rR, rG, rB)
              }
              if max(abs(lR - refL.0), max(abs(lG - refL.1), abs(lB - refL.2))) <= 6 {
                consistentLeft += 1
              }
              if max(abs(rR - refR.0), max(abs(rG - refR.1), abs(rB - refR.2))) <= 6 {
                consistentRight += 1
              }
            }
          }
          if stepVotes >= minVotes && consistentLeft >= minVotes && consistentRight >= minVotes {
            dividerX = x
            break
          }
        }
      }

      let cropEdge: Int
      if let dividerX {
        cropEdge = innerEdgeOnRight ? min(xHi + 2, dividerX + 2) : max(xLo - 2, dividerX - 2)
      } else {
        cropEdge = innerEdgeOnRight ? xHi : xLo
      }
      return (cutY, cropEdge)
    }
  }

}

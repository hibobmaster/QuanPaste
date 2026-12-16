import CoreGraphics
import Foundation

/// A horizontal RGB + luminance sample for each source scanline, in top-to-bottom order.
/// Keeps vertical resolution intact so integer offsets are exact even on Retina.
struct ScanLines {
  let height: Int
  let stride = 96
  let bytes: [UInt8]
  let rgba: [UInt8]
  let keys: [UInt64]
  let textured: [Bool]

  private var innerStart: Int { 2 }
  private var innerEnd: Int { stride - 3 }
  private var innerCount: Int { innerEnd - innerStart }

  init?(_ image: CGImage) {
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
  private func pixelDiff(_ y: Int, _ next: ScanLines, _ row: Int, _ x: Int) -> Int {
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

  /// Match `next` scrolled downward relative to `self` (`next[y] ≈ self[y + shift]`).
  /// Handles fixed sidebars (via active horizontal column detection), fixed and translucent
  /// sticky headers/footers (via contiguous band extraction), floating overlays (via outlier-
  /// tolerant row matching), and repeated patterns (via coarse-to-fine + full-res tie-breaking).
  func match(
    _ next: ScanLines, after start: Int,
    prevImage: CGImage? = nil, nextImage: CGImage? = nil, hintShift: Int? = nil
  ) -> Match? {
    guard height == next.height else { return nil }

    // 1. Identify which rows and which columns actually changed between frames.
    //    Stationary sidebars (e.g. Slack, Notion, Notes, VS Code) have ~0 column change
    //    and are excluded so they cannot poison alignment.
    var rawDiff = [Int](repeating: 0, count: height)
    var colChanged = [Int](repeating: 0, count: stride)
    for y in 0..<height {
      var sum = 0
      for x in innerStart..<innerEnd {
        let d = min(48, pixelDiff(y, next, y, x))
        sum += d
        if d > 8 { colChanged[x] += 1 }
      }
      rawDiff[y] = sum
    }
    let rawNoise = max(12, innerCount / 5)
    guard let rawTop = rawDiff.firstIndex(where: { $0 > rawNoise }),
      let rawLast = rawDiff.lastIndex(where: { $0 > rawNoise })
    else { return nil }
    let rawSpan = rawLast + 1 - rawTop
    guard rawSpan > max(12, rawSpan / 8) else { return nil }

    let colThreshold = max(3, rawSpan / 28)
    var activeCols = [Int]()
    activeCols.reserveCapacity(innerCount)
    for x in innerStart..<innerEnd where colChanged[x] >= colThreshold {
      activeCols.append(x)
    }
    if activeCols.count < 6 {
      activeCols = Array(innerStart..<innerEnd)
    }
    let activeCount = activeCols.count

    // Recompute per-row difference strictly on active columns.
    var difference = [Int](repeating: 0, count: height)
    for y in rawTop...rawLast {
      var sum = 0
      for x in activeCols {
        sum += min(48, pixelDiff(y, next, y, x))
      }
      difference[y] = sum
    }
    let rowNoise = max(8, activeCount / 5)
    guard let top = difference.firstIndex(where: { $0 > rowNoise }),
      let last = difference.lastIndex(where: { $0 > rowNoise })
    else { return nil }
    let end = last + 1
    let span = end - top
    let overlap = max(12, span / 8)
    guard span > overlap else { return nil }
    let maxShift = span - overlap

    // 2. Candidate generation:
    //    (a) Row-hash voting over active columns ONLY (works even with fixed sidebars).
    var selfHashes = [UInt64](repeating: 0, count: height)
    var nextHashes = [UInt64](repeating: 0, count: height)
    rgba.withUnsafeBufferPointer { selfBuf in
      next.rgba.withUnsafeBufferPointer { nextBuf in
        let sPtr = selfBuf.baseAddress!
        let nPtr = nextBuf.baseAddress!
        for y in top..<end {
          var h1: UInt64 = 1_469_598_103_934_665_603
          var h2: UInt64 = 1_469_598_103_934_665_603
          let base = y * stride
          for x in activeCols {
            let p = (base + x) * 4
            let q1 = UInt64(
              ((Int(sPtr[p]) >> 3) << 10) | ((Int(sPtr[p + 1]) >> 3) << 5)
                | (Int(sPtr[p + 2]) >> 3))
            let q2 = UInt64(
              ((Int(nPtr[p]) >> 3) << 10) | ((Int(nPtr[p + 1]) >> 3) << 5)
                | (Int(nPtr[p + 2]) >> 3))
            h1 = (h1 ^ q1) &* 1_099_511_628_211
            h2 = (h2 ^ q2) &* 1_099_511_628_211
          }
          selfHashes[y] = h1
          nextHashes[y] = h2
        }
      }
    }
    var rowsByHash = [UInt64: [Int]]()
    for row in top..<end {
      let key = selfHashes[row]
      guard (rowsByHash[key]?.count ?? 0) < 9 else { continue }
      rowsByHash[key, default: []].append(row)
    }
    var votes = [Int: Int]()
    for row in top..<end {
      let key = nextHashes[row]
      guard let matches = rowsByHash[key], matches.count <= 8 else { continue }
      for index in matches where index > row && index - row <= maxShift {
        votes[index - row, default: 0] += 1
      }
    }
    let sortedVotes = votes.sorted { $0.value > $1.value }
    var candidateSet = Set<Int>(sortedVotes.prefix(10).map(\.key))

    //    (b) Fast coarse-to-fine 2D search whenever hash consensus isn't overwhelming,
    //        ensuring antialiased text, frosted headers, or dynamic margins never miss.
    let colStep = max(1, activeCount / 14)
    var sampleCols = [Int]()
    for i in Swift.stride(from: 0, to: activeCount, by: colStep) {
      sampleCols.append(activeCols[i])
    }
    let strongHashConsensus = (sortedVotes.first?.value ?? 0) >= max(16, span / 20)
    func runCoarseSearch() -> Set<Int> {
      var found = Set<Int>()
      let vStep = max(1, span / 180)
      var coarseScores = [(Int, Double)]()
      coarseScores.reserveCapacity(maxShift / vStep + 1)
      let sampleThresh = max(16, sampleCols.count * 2)
      rgba.withUnsafeBufferPointer { selfBuf in
        next.rgba.withUnsafeBufferPointer { nextBuf in
          let sPtr = selfBuf.baseAddress!
          let nPtr = nextBuf.baseAddress!
          for shift in Swift.stride(from: 1, through: maxShift, by: vStep) {
            let count = span - shift
            let rowStep = max(1, count / 30)
            var good = 0
            var total = 0
            var errSum = 0
            for y in Swift.stride(from: top, to: end - shift, by: rowStep) {
              var delta = 0
              let baseA = (y + shift) * stride
              let baseB = y * stride
              for x in sampleCols {
                let ia = (baseA + x) * 4
                let ib = (baseB + x) * 4
                let dr = abs(Int(sPtr[ia]) - Int(nPtr[ib]))
                let dg = abs(Int(sPtr[ia + 1]) - Int(nPtr[ib + 1]))
                let db = abs(Int(sPtr[ia + 2]) - Int(nPtr[ib + 2]))
                delta += min(40, max(dr, max(dg, db)))
              }
              if delta <= sampleThresh { good += 1 }
              errSum += delta
              total += 1
            }
            if total > 0 {
              let score =
                Double(good) / Double(total)
                - Double(errSum) / Double(total * max(1, sampleCols.count) * 40)
              coarseScores.append((shift, score))
            }
          }
        }
      }
      coarseScores.sort { $0.1 > $1.1 }
      for (s, _) in coarseScores.prefix(8) {
        let lo = max(1, s - vStep)
        let hi = min(maxShift, s + vStep)
        for d in lo...hi { found.insert(d) }
      }
      return found
    }

    if !strongHashConsensus {
      candidateSet.formUnion(runCoarseSearch())
    }
    for d in 1...min(3, maxShift) { candidateSet.insert(d) }
    if let hintShift, hintShift >= 1, hintShift <= maxShift {
      for d in max(1, hintShift - 1)...min(maxShift, hintShift + 1) { candidateSet.insert(d) }
    }

    func preRank(_ set: Set<Int>) -> [Int] {
      guard set.count > 10 else { return Array(set) }
      let sampleThresh = max(16, sampleCols.count * 2)
      var quick = [(Int, Double)]()
      quick.reserveCapacity(set.count)
      rgba.withUnsafeBufferPointer { selfBuf in
        next.rgba.withUnsafeBufferPointer { nextBuf in
          let sPtr = selfBuf.baseAddress!
          let nPtr = nextBuf.baseAddress!
          for d in set {
            let count = span - d
            let rowStep = max(1, count / 24)
            var errSum = 0
            var good = 0
            var total = 0
            for y in Swift.stride(from: top, to: end - d, by: rowStep) {
              var delta = 0
              let baseA = (y + d) * stride
              let baseB = y * stride
              for x in sampleCols {
                let ia = (baseA + x) * 4
                let ib = (baseB + x) * 4
                let dr = abs(Int(sPtr[ia]) - Int(nPtr[ib]))
                let dg = abs(Int(sPtr[ia + 1]) - Int(nPtr[ib + 1]))
                let db = abs(Int(sPtr[ia + 2]) - Int(nPtr[ib + 2]))
                delta += min(40, max(dr, max(dg, db)))
              }
              if delta <= sampleThresh { good += 1 }
              errSum += delta
              total += 1
            }
            let s =
              Double(good) / Double(max(1, total))
              - Double(errSum) / Double(max(1, total * sampleCols.count) * 40)
            quick.append((d, s))
          }
        }
      }
      quick.sort { $0.1 > $1.1 }
      return Array(quick.prefix(10).map(\.0))
    }

    // 3. Full active-column verification with contiguous band extraction (handles frosted /
    //    translucent headers & footers) and outlier-tolerant matching (handles floating buttons).
    struct CandidateScore {
      let match: Match
      let confidence: Double
      let meanErr: Double
    }
    var scored = [CandidateScore]()
    let matchLimit = activeCount * 3
    let evidenceLimit = activeCount * 2
    let exactLimit = max(8, activeCount / 6)
    let maxOutliers = max(1, activeCount * 18 / 100)

    var rowMatched = [Bool](repeating: false, count: height)
    var rowErr = [Int](repeating: 0, count: height)
    var rowEvidence = [Bool](repeating: false, count: height)
    var rowExact = [Bool](repeating: false, count: height)

    func evaluate(_ batch: [Int]) {
      rgba.withUnsafeBufferPointer { selfBuf in
        next.rgba.withUnsafeBufferPointer { nextBuf in
          let sPtr = selfBuf.baseAddress!
          let nPtr = nextBuf.baseAddress!
          for d in batch {
            let count = span - d
            guard count >= overlap else { continue }

            for y in top..<(end - d) {
              var sum = 0
              var outlierCount = 0
              var outlierSum = 0
              let baseA = (y + d) * stride
              let baseB = y * stride
              for x in activeCols {
                let ia = (baseA + x) * 4
                let ib = (baseB + x) * 4
                let dr = abs(Int(sPtr[ia]) - Int(nPtr[ib]))
                let dg = abs(Int(sPtr[ia + 1]) - Int(nPtr[ib + 1]))
                let db = abs(Int(sPtr[ia + 2]) - Int(nPtr[ib + 2]))
                let e = min(48, max(dr, max(dg, db)))
                sum += e
                if e > 22 {
                  outlierCount += 1
                  outlierSum += e
                }
              }
              let effectiveErr: Int
              let isMatch: Bool
              if sum <= matchLimit {
                effectiveErr = sum
                isMatch = true
              } else if outlierCount <= maxOutliers {
                let trimmed = sum - outlierSum
                let kept = max(1, activeCount - outlierCount)
                if trimmed <= kept * 2 {
                  var changedCols = 0
                  var changedMatch = 0
                  for x in activeCols {
                    let ib = (baseB + x) * 4
                    let z0 = abs(Int(sPtr[ib]) - Int(nPtr[ib]))
                    let z1 = abs(Int(sPtr[ib + 1]) - Int(nPtr[ib + 1]))
                    let z2 = abs(Int(sPtr[ib + 2]) - Int(nPtr[ib + 2]))
                    if max(z0, max(z1, z2)) > 8 {
                      changedCols += 1
                      let ia = (baseA + x) * 4
                      let d0 = abs(Int(sPtr[ia]) - Int(nPtr[ib]))
                      let d1 = abs(Int(sPtr[ia + 1]) - Int(nPtr[ib + 1]))
                      let d2 = abs(Int(sPtr[ia + 2]) - Int(nPtr[ib + 2]))
                      if max(d0, max(d1, d2)) <= 14 { changedMatch += 1 }
                    }
                  }
                  if changedCols >= 3 && changedMatch * 100 >= changedCols * 75 {
                    effectiveErr = trimmed * activeCount / kept
                    isMatch = true
                  } else {
                    effectiveErr = sum
                    isMatch = false
                  }
                } else {
                  effectiveErr = sum
                  isMatch = false
                }
              } else {
                effectiveErr = sum
                isMatch = false
              }
              rowMatched[y] = isMatch
              rowErr[y] = effectiveErr
              if difference[y] > rowNoise {
                let ev =
                  isMatch && effectiveErr <= evidenceLimit && effectiveErr * 2 < difference[y]
                rowEvidence[y] = ev
                rowExact[y] = ev && effectiveErr <= exactLimit
              } else {
                rowEvidence[y] = false
                rowExact[y] = false
              }
            }

            // Kadane's algorithm to isolate the contiguous scrolling band, trimming any
            // translucent / blurred sticky header at top or sticky footer at bottom.
            var bestSum = Int.min
            var bestStart = top
            var bestEnd = top
            var curSum = 0
            var curStart = top
            for y in top..<(end - d) {
              let weight = rowMatched[y] ? 1 : -3
              if curSum <= 0 {
                curSum = weight
                curStart = y
              } else {
                curSum += weight
              }
              if curSum > bestSum {
                bestSum = curSum
                bestStart = curStart
                bestEnd = y + 1
              }
            }
            var bandTop = bestStart
            var bandEnd = bestEnd
            while bandTop < bandEnd && !rowMatched[bandTop] { bandTop += 1 }
            while bandEnd > bandTop && !rowMatched[bandEnd - 1] { bandEnd -= 1 }

            let bandLen = bandEnd - bandTop
            guard bandLen >= overlap, bandLen * 100 >= count * 35 else { continue }

            var bad = 0
            var possible = 0
            var evidence = 0
            var exact = 0
            var errAccum = 0
            var errCount = 0
            let minSeam = max(bandTop, start - d + 1)
            let maxSeam = bandEnd - 1
            guard minSeam <= maxSeam else { continue }
            var validSeamRows = 0

            for y in bandTop..<bandEnd {
              if rowMatched[y] {
                if y >= minSeam && y <= maxSeam { validSeamRows += 1 }
              } else {
                bad += 1
              }
              if difference[y] > rowNoise {
                possible += 1
                errAccum += rowErr[y]
                errCount += 1
                if rowEvidence[y] {
                  evidence += 1
                  if rowExact[y] { exact += 1 }
                }
              }
            }

            let minValidRows = max(3, min(overlap / 8, (maxSeam - minSeam + 1) / 2))
            guard validSeamRows >= minValidRows,
              bad * 100 <= bandLen * 25,
              evidence >= max(4, bandLen / 80),
              evidence * 2 >= possible
            else { continue }

            // Keep seam anchored in the upper-middle of the clean band so repeated small scrolls
            // never ratchet `tail.start` down toward the bottom of the viewport.
            let anchor = bandTop + min(max(12, bandLen / 4), max(12, span / 3))
            let targetSeam = min(maxSeam, max(minSeam, anchor))
            var chosenSeam: Int?
            var chosenErr = Int.max
            var chosenDist = Int.max
            let searchLo = max(minSeam, targetSeam - 24)
            let searchHi = min(maxSeam, targetSeam + 24)
            for y in searchLo...searchHi where rowMatched[y] {
              let e = rowErr[y]
              let dist = abs(y - targetSeam)
              if e < chosenErr || (e == chosenErr && dist < chosenDist) {
                chosenErr = e
                chosenDist = dist
                chosenSeam = y
              }
            }
            if chosenSeam == nil {
              for y in minSeam...maxSeam where rowMatched[y] {
                let dist = abs(y - targetSeam)
                if dist < chosenDist {
                  chosenDist = dist
                  chosenSeam = y
                }
              }
            }
            guard let seam = chosenSeam else { continue }

            let meanErr = Double(errAccum) / Double(max(1, errCount))
            let errPenalty = meanErr / Double(max(1, activeCount) * 6)
            let confidence =
              (Double(evidence) + 0.55 * Double(exact)) / Double(max(1, possible))
              - Double(bad) / Double(max(1, bandLen))
              - 0.20 * errPenalty
              + 0.04 * Double(bandLen) / Double(max(1, span))
            scored.append(
              CandidateScore(
                match: Match(shift: d, seam: seam, bandTop: bandTop, bandEnd: bandEnd),
                confidence: confidence, meanErr: meanErr))
          }
        }
      }
    }

    let initialBatch = preRank(candidateSet)
    evaluate(initialBatch)
    if strongHashConsensus && (scored.map(\.confidence).max() ?? 0) < 1.0 {
      let extra = runCoarseSearch().subtracting(initialBatch)
      if !extra.isEmpty { evaluate(preRank(extra)) }
    }

    scored.sort { $0.confidence > $1.confidence }
    guard var best = scored.first else { return nil }

    let activeMinX = activeCols.first ?? innerStart
    let activeMaxX = (activeCols.last ?? (innerEnd - 1)) + 1

    // 4. Local peak refinement (NMS within ±3px): pick the exact pixel shift without
    //    letting a 1px Retina neighbor falsely trigger ambiguity rejection.
    if let prevImage, let nextImage {
      let localPeak = scored.filter {
        abs($0.match.shift - best.match.shift) <= 3 && $0.confidence >= best.confidence * 0.94
      }
      if localPeak.count > 1 {
        var bestFullErr = Double.infinity
        for cand in localPeak.prefix(5) {
          if let err = Self.fullResError(
            prevImage, nextImage, shift: cand.match.shift, bandTop: cand.match.bandTop,
            bandEnd: cand.match.bandEnd, difference: difference, rowNoise: rowNoise,
            minColFrac: Double(activeMinX) / Double(stride),
            maxColFrac: Double(activeMaxX) / Double(stride))
          {
            if err < bestFullErr {
              bestFullErr = err
              best = cand
            }
          }
        }
      }
    }

    // 5. Distinct-peak ambiguity guard (> 3px apart), with full-res RGB tie-breaking.
    if let runnerUp = scored.first(where: { abs($0.match.shift - best.match.shift) > 3 }),
      runnerUp.confidence > best.confidence * 0.96
    {
      if let prevImage, let nextImage,
        let e1 = Self.fullResError(
          prevImage, nextImage, shift: best.match.shift, bandTop: best.match.bandTop,
          bandEnd: best.match.bandEnd, difference: difference, rowNoise: rowNoise,
          minColFrac: Double(activeMinX) / Double(stride),
          maxColFrac: Double(activeMaxX) / Double(stride)),
        let e2 = Self.fullResError(
          prevImage, nextImage, shift: runnerUp.match.shift, bandTop: runnerUp.match.bandTop,
          bandEnd: runnerUp.match.bandEnd, difference: difference, rowNoise: rowNoise,
          minColFrac: Double(activeMinX) / Double(stride),
          maxColFrac: Double(activeMaxX) / Double(stride))
      {
        if e1 < e2 * 0.85 { return best.match }
        if e2 < e1 * 0.85 { return runnerUp.match }
      }
      return nil
    }
    return best.match
  }

  /// Fast zero-copy full-resolution RGB error over informative rows in the active X range.
  private static func fullResError(
    _ a: CGImage, _ b: CGImage, shift: Int, bandTop: Int, bandEnd: Int,
    difference: [Int], rowNoise: Int, minColFrac: Double, maxColFrac: Double
  ) -> Double? {
    guard a.width == b.width, a.height == b.height,
      a.bitsPerPixel == 32, b.bitsPerPixel == 32,
      a.bitsPerComponent == 8, b.bitsPerComponent == 8,
      let dataA = a.dataProvider?.data, let dataB = b.dataProvider?.data
    else { return nil }
    let w = a.width
    let xStart = max(0, min(w - 1, Int(Double(w) * minColFrac)))
    let xEnd = max(xStart + 1, min(w, Int(Double(w) * maxColFrac)))
    let xSpan = xEnd - xStart
    let xStep = max(1, xSpan / 96)

    var rows = [Int]()
    rows.reserveCapacity(64)
    let bandLen = bandEnd - bandTop
    let yStep = max(1, bandLen / 64)
    for y in Swift.stride(from: bandTop, to: bandEnd, by: yStep) where difference[y] > rowNoise {
      rows.append(y)
    }
    if rows.count < 8 {
      rows.removeAll(keepingCapacity: true)
      for y in Swift.stride(from: bandTop, to: bandEnd, by: yStep) { rows.append(y) }
    }
    guard !rows.isEmpty else { return nil }

    return withExtendedLifetime((dataA, dataB)) {
      guard let ptrA = CFDataGetBytePtr(dataA), let ptrB = CFDataGetBytePtr(dataB) else {
        return nil
      }
      let lenA = CFDataGetLength(dataA)
      let lenB = CFDataGetLength(dataB)
      let bprA = a.bytesPerRow
      let bprB = b.bytesPerRow
      var total = 0
      var count = 0
      for y in rows {
        let ay = y + shift
        guard ay >= 0, ay < a.height, y >= 0, y < b.height else { continue }
        let rowA = ay * bprA
        let rowB = y * bprB
        guard rowA + xEnd * 4 <= lenA, rowB + xEnd * 4 <= lenB else { continue }
        for x in Swift.stride(from: xStart, to: xEnd, by: xStep) {
          let ia = rowA + x * 4
          let ib = rowB + x * 4
          let d0 = abs(Int(ptrA[ia]) - Int(ptrB[ib]))
          let d1 = abs(Int(ptrA[ia + 1]) - Int(ptrB[ib + 1]))
          let d2 = abs(Int(ptrA[ia + 2]) - Int(ptrB[ib + 2]))
          total += min(64, max(d0, max(d1, d2)))
          count += 1
        }
      }
      return count > 0 ? Double(total) / Double(count) : nil
    }
  }
}

/// Each accepted frame contributes one independent strip. Supports bounded multi-step
/// undo (default 1 for minimal memory, configurable higher for interactive sessions)
/// and clean single-instance compositing of stationary left/right sidebars.
struct VerticalStitcher {
  enum Outcome: Equatable {
    case accepted(Int)
    case duplicate, backward, uncertain, limit
  }
  private struct Tail {
    let image: CGImage
    let lines: ScanLines
    let start: Int
  }
  private struct StepMargin {
    let left: Int
    let right: Int
    let bandTop: Int
    let bandBottom: Int
  }
  private let firstImage: CGImage
  private var tail: Tail
  private var undoStack = [Tail]()
  private var strips = [CGImage]()
  private var stepMargins = [StepMargin]()
  private let maxPixels: Int
  private let maxUndo: Int
  private(set) var height: Int
  private(set) var lastShift: Int?
  private(set) var lastScrollableSpan: Int?
  var width: Int { tail.image.width }
  var count: Int { strips.count + 1 }
  var canUndo: Bool { !undoStack.isEmpty }
  var undoCount: Int { undoStack.count }

  init?(_ image: CGImage, maxPixels: Int = 100_000_000, maxUndo: Int = 1) {
    guard max(image.height, image.width) <= 65535, image.width * image.height <= maxPixels,
      let lines = ScanLines(image)
    else { return nil }
    firstImage = image
    tail = Tail(image: image, lines: lines, start: 0)
    height = image.height
    self.maxPixels = maxPixels
    self.maxUndo = max(1, maxUndo)
  }

  mutating func append(_ image: CGImage, hintShift: Int? = nil) -> Outcome {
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
  private func compositeSidebars(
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
  private static func detectStationaryMargins(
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

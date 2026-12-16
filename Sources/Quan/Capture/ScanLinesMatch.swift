import CoreGraphics
import Foundation

extension ScanLines {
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

import AppKit

/// A screen-space window or UI surface snapshot used for hover region detection during capture.
struct DetectedWindow: Equatable {
  enum Kind: Equatable {
    case menuBar
    case floating
    case window
    case widget
  }

  let pid: pid_t
  let windowID: CGWindowID
  let layer: Int
  let bounds: CGRect
  let kind: Kind

  /// Raw window metadata extracted from CGWindowListCopyWindowInfo for pure, testable filtering.
  struct RawInfo {
    let pid: pid_t
    let windowID: CGWindowID
    let layer: Int
    let alpha: Double
    let owner: String
    let name: String
    let bounds: CGRect
  }

  /// Queries WindowServer for on-screen windows in front-to-back order and filters out
  /// invisible overlays, tiny helper proxies, and cursor/shield layers.
  static func ordered(
    excludingPID: pid_t = getpid(),
    screens: [CGRect] = quartzScreenRects()
  ) -> [Self] {
    guard
      let list = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return [] }
    let raw: [RawInfo] = list.compactMap { w in
      guard let pid = w[kCGWindowOwnerPID as String] as? pid_t,
        let id = w[kCGWindowNumber as String] as? UInt32,
        let layer = w[kCGWindowLayer as String] as? Int,
        let loc = w[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: loc)
      else { return nil }
      let alpha = w[kCGWindowAlpha as String] as? Double ?? 1
      let owner = w[kCGWindowOwnerName as String] as? String ?? ""
      let name = w[kCGWindowName as String] as? String ?? ""
      return RawInfo(
        pid: pid, windowID: id, layer: layer, alpha: alpha, owner: owner, name: name, bounds: rect)
    }
    return filter(raw, excludingPID: excludingPID, screens: screens)
  }

  static func quartzScreenRects() -> [CGRect] {
    guard let mainTop = NSScreen.screens.first?.frame.maxY else { return [] }
    return NSScreen.screens.map { s in
      CGRect(
        x: s.frame.minX, y: mainTop - s.frame.maxY, width: s.frame.width, height: s.frame.height)
    }
  }

  private static let ignoredSystemOwners: Set<String> = [
    "Window Server", "WindowManager", "Wallpaper", "CursorUIViewService", "screencaptureui",
  ]

  static func filter(
    _ raw: [RawInfo], excludingPID: pid_t, screens: [CGRect]
  ) -> [Self] {
    func coversFullScreen(_ rect: CGRect) -> Bool {
      screens.contains { s in
        s.width > 0 && s.height > 0
          && rect.width >= s.width * 0.95 && rect.height >= s.height * 0.95
      }
    }

    var result = [Self]()
    for w in raw {
      guard w.pid != excludingPID, w.alpha > 0.05 else { continue }
      let r = w.bounds
      guard r.width >= 24, r.height >= 24 else { continue }
      // Ignore cursor/screensaver/shield layers.
      guard w.layer < 1000 else { continue }

      if w.layer == 24 && w.owner == "Window Server" && r.height <= 48
        && (w.name == "Menubar" || r.width >= 300)
      {
        result.append(Self(pid: w.pid, windowID: w.windowID, layer: w.layer, bounds: r, kind: .menuBar))
        continue
      }

      if w.layer > 0 {
        // Keep floating panels, popovers, Spotlight/Raycast, Control Center popovers,
        // notification banners, and popup/context menus; drop full-screen click-catchers
        // (e.g. Dock's full-screen layer-20 backdrop) and Window Server chrome.
        let allowedLayer = (1...25).contains(w.layer) || (100...103).contains(w.layer)
        guard allowedLayer, !ignoredSystemOwners.contains(w.owner), !coversFullScreen(r) else {
          continue
        }
        result.append(
          Self(pid: w.pid, windowID: w.windowID, layer: w.layer, bounds: r, kind: .floating))
        continue
      }

      if w.layer == 0 {
        guard !ignoredSystemOwners.contains(w.owner), w.owner != "Dock" else { continue }
        result.append(Self(pid: w.pid, windowID: w.windowID, layer: 0, bounds: r, kind: .window))
        continue
      }

      // Desktop widgets (Sonoma/Sequoia Notification Center widgets below layer 0).
      if w.layer < 0 && w.owner == "Notification Center" && r.width >= 64 && r.height >= 64
        && !coversFullScreen(r)
      {
        result.append(Self(pid: w.pid, windowID: w.windowID, layer: w.layer, bounds: r, kind: .widget))
      }
    }
    return result
  }
}

/// A selectable capture candidate presented to the user while hovering before clicking.
struct DetectedChoice: Equatable {
  enum Kind: Equatable {
    case window
    case floating
    case menuBar
    case widget
    case scrollArea
    case region
    case element
    case visual
    case behindWindow
    case screen

    var label: String {
      switch self {
      case .window: return tr("region.window")
      case .floating: return tr("region.panel")
      case .menuBar: return tr("region.menu_bar")
      case .widget: return tr("region.widget")
      case .scrollArea: return tr("region.scroll_area")
      case .region: return tr("region.region")
      case .element: return tr("region.element")
      case .visual: return tr("region.box")
      case .behindWindow: return tr("region.behind")
      case .screen: return tr("region.screen")
      }
    }
  }

  let rect: CGRect
  let kind: Kind
}

/// Raw Accessibility element sample collected off the main thread.
struct AXRegionSample: Equatable {
  let rect: CGRect
  let role: String
  let subrole: String
  let edgeConfirmed: Bool

  init(rect: CGRect, role: String, subrole: String = "", edgeConfirmed: Bool = false) {
    self.rect = rect
    self.role = role
    self.subrole = subrole
    self.edgeConfirmed = edgeConfirmed
  }
}

/// User-selected or inferred target granularity when hovering inside a window.
enum DetectionScope: Equatable {
  case auto
  case window
  case container
  case element
  case behindWindow
  case screen
}

/// Ordered candidate ring plus the naturally selected default index for the current pointer.
struct DetectionPlan: Equatable {
  let choices: [DetectedChoice]
  let defaultIndex: Int
}

/// Pure region-detection planner: turns WindowServer snapshots, AX hierarchies, and Sobel edge
/// boxes into a stable, deduplicated, window-first candidate ring matching normal user expectations.
enum RegionDetector {
  /// Returns true when two rects differ by at most `tolerance` pixels on every edge.
  static func nearlyEqual(_ a: CGRect, _ b: CGRect, tolerance: CGFloat) -> Bool {
    abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
      && abs(a.maxX - b.maxX) <= tolerance && abs(a.maxY - b.maxY) <= tolerance
  }

  /// Resolves the ordered list of distinct windows covering `point` (front-to-back).
  /// Merges split browser/AppKit header strips (tabs, toolbar, status bubbles) with their
  /// underlying same-PID main window so hovering over a browser tab bar selects the full window.
  static func windows(
    at point: CGPoint, in ordered: [DetectedWindow]
  ) -> (primary: DetectedWindow?, primaryBounds: CGRect?, auxSubRect: CGRect?, behind: [DetectedWindow]) {
    let hitIndices = ordered.indices.filter { ordered[$0].bounds.contains(point) }
    guard let firstIdx = hitIndices.first else {
      return (nil, nil, nil, [])
    }
    let front = ordered[firstIdx]
    var primary = front
    var primaryBounds = front.bounds
    var auxSubRect: CGRect?

    // Handle Chromium / Safari / AppKit full-screen split chrome windows (thin header bars or
    // bottom link-preview status bubbles stacked with the same app's main layer-0 window).
    if front.kind == .window {
      func bridgeHeaders(above main: DetectedWindow, from siblings: [DetectedWindow]) -> (
        composite: CGRect, bridgedIDs: Set<CGWindowID>
      ) {
        let strips = siblings.filter { s in
          s.pid == main.pid && s.kind == .window && s.windowID != main.windowID
            && s.bounds.height <= 140
            && abs(s.bounds.minX - main.bounds.minX) <= 2
            && abs(s.bounds.width - main.bounds.width) <= 2
            && s.bounds.minY <= main.bounds.minY + 2
            && s.bounds.maxY <= main.bounds.midY
        }.sorted { $0.bounds.maxY > $1.bounds.maxY }
        var composite = main.bounds
        var top = main.bounds.minY
        var ids = Set<CGWindowID>()
        for strip in strips {
          if strip.bounds.maxY >= top - 2 {
            composite = composite.union(strip.bounds)
            top = min(top, strip.bounds.minY)
            ids.insert(strip.windowID)
          }
        }
        return (composite, ids)
      }

      var promoted = false
      for candidateIdx in (firstIdx + 1)..<ordered.count {
        let candidate = ordered[candidateIdx]
        guard candidate.pid == front.pid && candidate.kind == .window else { continue }
        let frontArea = front.bounds.width * front.bounds.height
        let candArea = candidate.bounds.width * candidate.bounds.height
        let isBottomBubble =
          front.bounds.height <= 44
          && front.bounds.width < candidate.bounds.width * 0.75
          && front.bounds.minY >= candidate.bounds.midY
        let isTopStrip =
          front.bounds.height <= 140
          && abs(front.bounds.minX - candidate.bounds.minX) <= 2
          && abs(front.bounds.width - candidate.bounds.width) <= 2
          && front.bounds.minY <= candidate.bounds.minY + 4
        let insideMain =
          (isBottomBubble || isTopStrip)
          && candidate.bounds.insetBy(dx: -2, dy: -2).contains(front.bounds)
          && frontArea < candArea * 0.45
        if insideMain {
          let bridged = bridgeHeaders(above: candidate, from: Array(ordered[..<candidateIdx]))
          primary = candidate
          primaryBounds = bridged.composite
          if !nearlyEqual(front.bounds, bridged.composite, tolerance: 4) {
            auxSubRect = front.bounds
          }
          promoted = true
          break
        }
        if front.bounds.height <= 140 && candidate.bounds.height > front.bounds.height * 1.5 {
          let bridged = bridgeHeaders(above: candidate, from: Array(ordered[..<candidateIdx]))
          if bridged.bridgedIDs.contains(front.windowID) {
            primary = candidate
            primaryBounds = bridged.composite
            if !nearlyEqual(front.bounds, bridged.composite, tolerance: 4) {
              auxSubRect = front.bounds
            }
            promoted = true
            break
          }
        }
      }

      // If the cursor is already on the main document window, still include any contiguous
      // same-PID header/tab/toolbar strips sitting directly above it in the full window rect.
      if !promoted {
        let bridged = bridgeHeaders(above: front, from: Array(ordered[..<firstIdx]))
        if !bridged.bridgedIDs.isEmpty {
          primaryBounds = bridged.composite
          if !nearlyEqual(front.bounds, bridged.composite, tolerance: 4) {
            auxSubRect = front.bounds
          }
        }
      }
    }

    // Collect distinct underlying windows containing `point` (excluding duplicates of primary).
    var behind = [DetectedWindow]()
    for idx in hitIndices.dropFirst() {
      let candidate = ordered[idx]
      if candidate.windowID == primary.windowID { continue }
      if candidate.pid == primary.pid && nearlyEqual(candidate.bounds, primaryBounds, tolerance: 4) {
        continue
      }
      if behind.contains(where: { nearlyEqual($0.bounds, candidate.bounds, tolerance: 4) }) {
        continue
      }
      behind.append(candidate)
    }
    return (primary, primaryBounds, auxSubRect, behind)
  }

  private enum SemanticTier: Int, Comparable {
    case inlineText = 1
    case element = 2
    case genericContainer = 3
    case visual = 4
    case scrollArea = 5
    case structural = 6
    case media = 7
    case modal = 8

    static func < (lhs: Self, rhs: Self) -> Bool {
      lhs.rawValue < rhs.rawValue
    }
  }

  private struct SubCandidate {
    var choice: DetectedChoice
    let tier: SemanticTier
    var edgeConfirmed: Bool
    var area: CGFloat { choice.rect.width * choice.rect.height }
  }

  private static let clippingRoles: Set<String> = [
    kAXScrollAreaRole, "AXWebArea", kAXSplitGroupRole, kAXTabGroupRole, kAXSheetRole, "AXPopover",
    kAXDrawerRole,
  ]

  private static let modalRoles: Set<String> = [
    kAXSheetRole, "AXPopover", "AXDialog", "AXApplicationDialog",
  ]

  private static let modalSubroles: Set<String> = [
    "AXDialog", "AXFloatingWindow", "AXSheet", "AXApplicationDialog",
  ]

  private static let mediaRoles: Set<String> = [
    kAXImageRole, "AXCanvas", "AXVideo", "AXFigure",
  ]

  private static let scrollRoles: Set<String> = [
    kAXScrollAreaRole, "AXWebArea",
  ]

  private static let structuralRoles: Set<String> = [
    kAXSplitGroupRole, kAXToolbarRole, kAXTabGroupRole, kAXOutlineRole, kAXTableRole, kAXListRole,
    kAXBrowserRole, kAXDrawerRole, "AXSection", "AXLandmarkMain", "AXLandmarkNavigation",
    "AXLandmarkComplementary", "AXLandmarkBanner", "AXLandmarkContentInfo", "AXArticle",
    "AXTextArea", "AXTabPanel", "AXGrid",
  ]

  private static let genericContainerRoles: Set<String> = [
    kAXGroupRole, "AXLayoutArea",
  ]

  private static let inlineTextRoles: Set<String> = [
    kAXStaticTextRole, "AXLink", "AXHeading",
  ]

  /// Builds the ordered, deduplicated candidate ring for the current pointer location and
  /// selects the most natural default index matching normal user expectations.
  static func plan(
    cursor: CGPoint,
    full: CGRect,
    scale: CGFloat,
    preferScroll: Bool,
    primaryKind: DetectedWindow.Kind?,
    primaryRect: CGRect?,
    auxSubRect: CGRect?,
    behindRects: [CGRect],
    axSamples: [AXRegionSample],
    edgeBoxes: [CGRect],
    visualControls: [CGRect] = [],
    scope: DetectionScope = .auto,
    preferredAreaRatio: CGFloat? = nil,
    lockedBehindRect: CGRect? = nil
  ) -> DetectionPlan {
    let tol = max(4, 5 * scale)
    let minSubSide = max(18, 18 * scale)
    let minEdgeSide = max(24, 24 * scale)
    var choices = [DetectedChoice]()

    func alreadyPresent(_ r: CGRect) -> Bool {
      choices.contains { nearlyEqual($0.rect, r, tolerance: tol) }
    }

    func appendIfDistinct(_ r: CGRect, kind: DetectedChoice.Kind) {
      let clipped = r.integral.intersection(full)
      guard !clipped.isEmpty, clipped.width >= 2, clipped.height >= 2 else { return }
      guard !alreadyPresent(clipped) else { return }
      choices.append(DetectedChoice(rect: clipped, kind: kind))
    }

    let validPrimary: CGRect? = primaryRect.flatMap { r in
      let clipped = r.integral.intersection(full)
      return clipped.isEmpty ? nil : clipped
    }

    let clipBounds = validPrimary ?? full
    let windowArea = validPrimary.map { max(1, $0.width * $0.height) }
    var scrollArea: CGRect?
    var subCandidates = [SubCandidate]()

    func isWrapperDuplicate(_ a: CGRect, _ b: CGRect) -> Bool {
      if nearlyEqual(a, b, tolerance: tol) { return true }
      let areaA = a.width * a.height
      let areaB = b.width * b.height
      let (smaller, larger, smallArea, largeArea) =
        areaA <= areaB ? (a, b, areaA, areaB) : (b, a, areaB, areaA)
      guard largeArea > 0, smallArea / largeArea >= 0.90 else { return false }
      let slack = 4 * scale
      guard larger.insetBy(dx: -slack, dy: -slack).contains(smaller) else { return false }
      let maxDiff = max(
        abs(larger.minX - smaller.minX),
        max(
          abs(larger.maxX - smaller.maxX),
          max(abs(larger.minY - smaller.minY), abs(larger.maxY - smaller.maxY))))
      return maxDiff <= 18 * scale
    }

    func isNearPrimary(_ r: CGRect) -> Bool {
      guard let validPrimary, let windowArea else { return false }
      if nearlyEqual(r, validPrimary, tolerance: tol) { return true }
      let ratio = (r.width * r.height) / windowArea
      guard ratio >= 0.94 else { return false }
      let maxDiff = max(
        abs(validPrimary.minX - r.minX),
        max(
          abs(validPrimary.maxX - r.maxX),
          max(abs(validPrimary.minY - r.minY), abs(validPrimary.maxY - r.maxY))))
      return maxDiff <= 16 * scale
    }

    func addSubCandidate(
      _ raw: CGRect,
      kind: DetectedChoice.Kind,
      tier: SemanticTier,
      edgeConfirmed: Bool,
      minWidth: CGFloat,
      minHeight: CGFloat,
      containerClip: CGRect? = nil
    ) {
      let effectiveClip = containerClip ?? clipBounds
      let clipped = raw.integral.intersection(effectiveClip)
      guard !clipped.isEmpty, clipped.width >= minWidth, clipped.height >= minHeight else { return }
      guard clipped.contains(cursor) else { return }
      if isNearPrimary(clipped) { return }
      if nearlyEqual(clipped, full, tolerance: tol) { return }

      if let idx = subCandidates.firstIndex(where: { isWrapperDuplicate($0.choice.rect, clipped) }) {
        let existing = subCandidates[idx]
        let combinedEdge = existing.edgeConfirmed || edgeConfirmed
        if tier > existing.tier {
          subCandidates[idx] = SubCandidate(
            choice: DetectedChoice(rect: clipped, kind: kind),
            tier: tier,
            edgeConfirmed: combinedEdge)
        } else {
          subCandidates[idx].edgeConfirmed = combinedEdge
        }
        return
      }
      subCandidates.append(
        SubCandidate(
          choice: DetectedChoice(rect: clipped, kind: kind),
          tier: tier,
          edgeConfirmed: edgeConfirmed))
    }

    if let auxSubRect {
      addSubCandidate(
        auxSubRect, kind: .region, tier: .structural, edgeConfirmed: false, minWidth: minSubSide,
        minHeight: minSubSide)
    }

    // Walk root -> leaf to clip nested scrolled elements against ancestor viewports.
    var clippedSamples = [(sample: AXRegionSample, clipped: CGRect, clipRect: CGRect)]()
    clippedSamples.reserveCapacity(axSamples.count)
    var runningClip = clipBounds
    for idx in stride(from: axSamples.count - 1, through: 0, by: -1) {
      let sample = axSamples[idx]
      let currentClip = runningClip
      let clipped = sample.rect.integral.intersection(currentClip)
      guard !clipped.isEmpty, clipped.contains(cursor) else { continue }
      clippedSamples.append((sample, clipped, currentClip))
      if clippingRoles.contains(sample.role),
        clipped.width >= 48 * scale, clipped.height >= 48 * scale
      {
        runningClip = clipped
      }
    }
    clippedSamples.reverse()

    for entry in clippedSamples {
      let sample = entry.sample
      let clipped = entry.clipped
      let isScrollRole = scrollRoles.contains(sample.role)
      if preferScroll, scrollArea == nil, isScrollRole,
        clipped.width >= 96 * scale, clipped.height >= 96 * scale
      {
        scrollArea = clipped
      }

      let kind: DetectedChoice.Kind
      let tier: SemanticTier
      var minW = minSubSide
      var minH = minSubSide

      if modalRoles.contains(sample.role) || modalSubroles.contains(sample.subrole) {
        kind = .region
        tier = .modal
      } else if mediaRoles.contains(sample.role) {
        kind = .region
        tier = .media
      } else if isScrollRole {
        kind = .scrollArea
        tier = .scrollArea
      } else if structuralRoles.contains(sample.role) {
        kind = .region
        tier = .structural
      } else if genericContainerRoles.contains(sample.role) {
        kind = .region
        tier = .genericContainer
      } else if inlineTextRoles.contains(sample.role) {
        kind = .element
        tier = .inlineText
        minW = max(minSubSide, 28 * scale)
        minH = minSubSide
      } else {
        kind = .element
        tier = .element
      }

      addSubCandidate(
        clipped, kind: kind, tier: tier, edgeConfirmed: sample.edgeConfirmed, minWidth: minW,
        minHeight: minH, containerClip: entry.clipRect)
    }

    if !preferScroll, validPrimary != nil {
      if primaryKind != .menuBar {
        for rect in visualControls where clipBounds.contains(rect) {
          addSubCandidate(
            rect, kind: .element, tier: .element, edgeConfirmed: true,
            minWidth: 18 * scale, minHeight: 17 * scale)
        }
      }
      let matchTol = max(6, 8 * scale)
      for edgeBox in edgeBoxes {
        let clipped = edgeBox.integral.intersection(clipBounds)
        guard !clipped.isEmpty, clipped.width >= minEdgeSide, clipped.height >= minEdgeSide else {
          continue
        }
        guard clipped.contains(cursor) else { continue }
        if isNearPrimary(clipped) || nearlyEqual(clipped, full, tolerance: tol) { continue }
        if let idx = subCandidates.firstIndex(where: {
          nearlyEqual($0.choice.rect, clipped, tolerance: matchTol)
            || isWrapperDuplicate($0.choice.rect, clipped)
        }) {
          subCandidates[idx].edgeConfirmed = true
          if subCandidates[idx].tier == .genericContainer,
            !nearlyEqual(subCandidates[idx].choice.rect, clipped, tolerance: max(3, 3 * scale)),
            clipped.width * clipped.height < subCandidates[idx].area
          {
            subCandidates[idx].choice = DetectedChoice(rect: clipped, kind: .region)
          }
        } else {
          addSubCandidate(
            clipped, kind: .visual, tier: .visual, edgeConfirmed: true, minWidth: minEdgeSide,
            minHeight: minEdgeSide)
        }
      }
    }

    // Sort sub-regions largest -> smallest so Tab / Scroll-Down drills smoothly inward.
    subCandidates.sort { a, b in
      if abs(a.area - b.area) > 1 { return a.area > b.area }
      return a.choice.rect.minY < b.choice.rect.minY
    }

    func pickNaturalSubCandidate(from list: [SubCandidate]) -> SubCandidate? {
      guard !preferScroll, primaryKind == .window, let validPrimary, let windowArea else {
        return nil
      }
      // Top window chrome (titlebar/tabs/toolbar) and outer resize border -> default to window.
      if cursor.y >= validPrimary.maxY - 46 * scale { return nil }
      let borderDist = min(
        cursor.x - validPrimary.minX,
        min(validPrimary.maxX - cursor.x, cursor.y - validPrimary.minY))
      if borderDist <= 16 * scale { return nil }
      // Compact windows -> default to window.
      if validPrimary.width < 480 * scale || validPrimary.height < 360 * scale { return nil }

      // Enclosing modal sheet / popover / dialog always takes priority.
      let modals = list.filter {
        $0.tier == .modal && $0.choice.rect.width >= 100 * scale
          && $0.choice.rect.height >= 72 * scale
      }
      if let smallestModal = modals.min(by: { $0.area < $1.area }) {
        return smallestModal
      }

      let minAutoArea = (100 * scale) * (80 * scale)
      var best: SubCandidate?
      var bestScore = -Double.infinity
      for item in list {
        let r = item.choice.rect
        guard r.width >= 96 * scale, r.height >= 72 * scale, item.area >= minAutoArea else {
          continue
        }
        let ratio = item.area / windowArea
        guard (0.015...0.85).contains(ratio) else { continue }
        let baseScore: Double
        switch item.tier {
        case .media:
          baseScore = 32
        case .structural, .scrollArea:
          baseScore = item.edgeConfirmed ? 30 : 22
        case .genericContainer:
          guard item.edgeConfirmed else { continue }
          baseScore = 28
        case .visual:
          baseScore = 26
        case .modal, .element, .inlineText:
          continue
        }
        let specificityBonus = 8.0 * (1.0 - min(1.0, Double(ratio) / 0.65))
        let score = baseScore + specificityBonus
        if score > bestScore + 0.001
          || (abs(score - bestScore) <= 0.001 && best != nil && item.area < best!.area)
        {
          bestScore = score
          best = item
        }
      }
      return best
    }

    let naturalTarget = pickNaturalSubCandidate(from: subCandidates)

    // Scale-balanced pruning when > 6 sub-regions: keep natural target, largest pane,
    // innermost element, and geometrically spread intermediates.
    if subCandidates.count > 6 {
      var keep = Set<Int>([0, subCandidates.count - 1])
      if let naturalTarget,
        let natIdx = subCandidates.firstIndex(where: { $0.choice == naturalTarget.choice })
      {
        keep.insert(natIdx)
      }
      while keep.count < 6 {
        var bestIdx: Int?
        var bestValue = -Double.infinity
        for idx in subCandidates.indices where !keep.contains(idx) {
          let logArea = log(max(1.0, Double(subCandidates[idx].area)))
          let minDist =
            keep.map { abs(logArea - log(max(1.0, Double(subCandidates[$0].area)))) }.min() ?? 10.0
          let tierBonus =
            Double(subCandidates[idx].tier.rawValue) * 0.12
            + (subCandidates[idx].edgeConfirmed ? 0.15 : 0.0)
          let value = minDist + tierBonus
          if value > bestValue {
            bestValue = value
            bestIdx = idx
          }
        }
        guard let pick = bestIdx else { break }
        keep.insert(pick)
      }
      subCandidates = keep.sorted().map { subCandidates[$0] }
    }

    if preferScroll, let scrollArea {
      appendIfDistinct(scrollArea, kind: .scrollArea)
    }

    if let validPrimary, let primaryKind {
      let choiceKind: DetectedChoice.Kind
      switch primaryKind {
      case .menuBar: choiceKind = .menuBar
      case .floating: choiceKind = .floating
      case .widget: choiceKind = .widget
      case .window: choiceKind = .window
      }
      appendIfDistinct(validPrimary, kind: choiceKind)
    }

    for sub in subCandidates {
      appendIfDistinct(sub.choice.rect, kind: sub.choice.kind)
    }

    for behind in behindRects {
      appendIfDistinct(behind, kind: .behindWindow)
    }

    appendIfDistinct(full, kind: .screen)

    let defaultIndex: Int
    if choices.isEmpty {
      defaultIndex = 0
    } else if preferScroll {
      defaultIndex = 0
    } else {
      switch scope {
      case .window:
        defaultIndex =
          choices.firstIndex(where: {
            $0.kind == .window || $0.kind == .floating || $0.kind == .menuBar || $0.kind == .widget
          }) ?? 0
      case .screen:
        defaultIndex = choices.lastIndex(where: { $0.kind == .screen }) ?? (choices.count - 1)
      case .behindWindow:
        if let lockedBehindRect,
          let matched = choices.firstIndex(where: {
            $0.kind == .behindWindow && nearlyEqual($0.rect, lockedBehindRect, tolerance: tol)
          })
        {
          defaultIndex = matched
        } else {
          defaultIndex = choices.firstIndex(where: { $0.kind == .behindWindow }) ?? 0
        }
      case .element:
        defaultIndex =
          choices.lastIndex(where: { $0.kind == .element })
          ?? choices.lastIndex(where: {
            $0.kind == .scrollArea || $0.kind == .region || $0.kind == .visual
          }) ?? 0
      case .container:
        let containerIndices = choices.indices.filter {
          let k = choices[$0].kind
          return k == .scrollArea || k == .region || k == .visual
        }
        if let preferredAreaRatio, let windowArea, !containerIndices.isEmpty {
          defaultIndex =
            containerIndices.min(by: { a, b in
              let rA = (choices[a].rect.width * choices[a].rect.height) / windowArea
              let rB = (choices[b].rect.width * choices[b].rect.height) / windowArea
              return abs(rA - preferredAreaRatio) < abs(rB - preferredAreaRatio)
            }) ?? 0
        } else if let naturalTarget,
          let natIdx = choices.firstIndex(where: { $0 == naturalTarget.choice })
        {
          defaultIndex = natIdx
        } else {
          defaultIndex = containerIndices.first ?? 0
        }
      case .auto:
        if let naturalTarget,
          let natIdx = choices.firstIndex(where: { $0 == naturalTarget.choice })
        {
          defaultIndex = natIdx
        } else {
          defaultIndex = 0
        }
      }
    }

    return DetectionPlan(choices: choices, defaultIndex: defaultIndex)
  }

  /// Builds the ordered, deduplicated candidate ring for the current pointer location.
  static func buildChoices(
    cursor: CGPoint,
    full: CGRect,
    scale: CGFloat,
    preferScroll: Bool,
    primaryKind: DetectedWindow.Kind?,
    primaryRect: CGRect?,
    auxSubRect: CGRect?,
    behindRects: [CGRect],
    axSamples: [AXRegionSample],
    edgeBox: CGRect?
  ) -> [DetectedChoice] {
    plan(
      cursor: cursor,
      full: full,
      scale: scale,
      preferScroll: preferScroll,
      primaryKind: primaryKind,
      primaryRect: primaryRect,
      auxSubRect: auxSubRect,
      behindRects: behindRects,
      axSamples: axSamples,
      edgeBoxes: edgeBox.map { [$0] } ?? []
    ).choices
  }
}

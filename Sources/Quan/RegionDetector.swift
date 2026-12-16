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
      case .window: return tr("窗口", "視窗", "Window")
      case .floating: return tr("浮窗", "浮動視窗", "Panel")
      case .menuBar: return tr("菜单栏", "選單列", "Menu Bar")
      case .widget: return tr("小组件", "小工具", "Widget")
      case .scrollArea: return tr("滚动区域", "捲動區域", "Scroll Area")
      case .region: return tr("区域", "區域", "Region")
      case .element: return tr("元素", "元素", "Element")
      case .visual: return tr("识别框", "辨識框", "Box")
      case .behindWindow: return tr("下层窗口", "下層視窗", "Behind")
      case .screen: return tr("全屏", "全螢幕", "Screen")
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
  ) -> (primary: DetectedWindow?, primaryBounds: CGRect?, auxSubRect: CGRect?, behind: [DetectedWindow])
  {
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
        let insideMain =
          candidate.bounds.insetBy(dx: -2, dy: -2).contains(front.bounds)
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

  /// Container AX roles that represent meaningful visual sub-regions (panes, toolbars, cards).
  private static let containerRoles: Set<String> = [
    kAXScrollAreaRole, "AXWebArea", kAXSplitGroupRole, kAXGroupRole, kAXToolbarRole,
    kAXTabGroupRole, kAXOutlineRole, kAXTableRole, kAXListRole, kAXSheetRole, kAXDrawerRole,
    "AXSection", "AXLandmarkMain", "AXLandmarkNavigation", "AXArticle",
  ]

  /// Builds the ordered, deduplicated candidate ring for the current pointer location.
  ///
  /// Ordering in normal mode (`preferScroll == false`):
  ///   0. Primary window / panel / menu bar / widget (instant, rock-solid default)
  ///   1..k. Meaningful sub-regions inside that window (clipped to window, sorted largest → smallest)
  ///   k+1..m. Underlying windows containing cursor (front-to-back)
  ///   last. Full screen (always 1 step backward via Shift+Tab / Scroll Up from default!)
  ///
  /// Ordering in scroll mode (`preferScroll == true`):
  ///   0. Scrollable container (`AXScrollArea` / `AXWebArea`, ≥ 96×96pt) if found, else primary window
  ///   1..k. Primary window + remaining meaningful sub-regions
  ///   last. Full screen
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
    let tol = max(3, 4 * scale)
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

    // Extract best scroll area (when preferScroll) and meaningful sub-regions clipped to primary.
    let clipBounds = validPrimary ?? full
    var scrollArea: CGRect?
    var subRegions = [DetectedChoice]()

    func addSubRegion(_ raw: CGRect, kind: DetectedChoice.Kind, minSide: CGFloat) {
      let clipped = raw.integral.intersection(clipBounds)
      guard !clipped.isEmpty, clipped.width >= minSide, clipped.height >= minSide else { return }
      guard clipped.contains(cursor) else { return }
      if let validPrimary, nearlyEqual(clipped, validPrimary, tolerance: tol) { return }
      if nearlyEqual(clipped, full, tolerance: tol) { return }
      if subRegions.contains(where: { nearlyEqual($0.rect, clipped, tolerance: tol) }) { return }
      subRegions.append(DetectedChoice(rect: clipped, kind: kind))
    }

    if let auxSubRect {
      addSubRegion(auxSubRect, kind: .region, minSide: minSubSide)
    }

    for sample in axSamples {
      let clipped = sample.rect.integral.intersection(clipBounds)
      guard !clipped.isEmpty, clipped.contains(cursor) else { continue }
      let isScrollRole = sample.role == kAXScrollAreaRole || sample.role == "AXWebArea"
      if preferScroll, scrollArea == nil, isScrollRole,
        clipped.width >= 96 * scale, clipped.height >= 96 * scale
      {
        scrollArea = clipped
      }
      let kind: DetectedChoice.Kind
      if isScrollRole {
        kind = .scrollArea
      } else if containerRoles.contains(sample.role) {
        kind = .region
      } else {
        kind = .element
      }
      addSubRegion(clipped, kind: kind, minSide: minSubSide)
    }

    if !preferScroll, let edgeBox, validPrimary != nil {
      addSubRegion(edgeBox, kind: .visual, minSide: minEdgeSide)
    }

    // Sort sub-regions from largest (major panes/sections) to smallest (buttons/controls) so
    // Tab / Scroll-Down drills smoothly inward without random size jumps.
    subRegions.sort { a, b in
      let areaA = a.rect.width * a.rect.height
      let areaB = b.rect.width * b.rect.height
      if abs(areaA - areaB) > 1 { return areaA > areaB }
      return a.rect.minY < b.rect.minY
    }
    // Keep the candidate ring snappy and practical (avoid 12+ nested web wrapper divs),
    // while always preserving the innermost element directly under the cursor.
    if subRegions.count > 6 {
      let innermost = subRegions.last!
      subRegions = Array(subRegions.prefix(5)) + [innermost]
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

    for sub in subRegions {
      appendIfDistinct(sub.rect, kind: sub.kind)
    }

    for behind in behindRects {
      appendIfDistinct(behind, kind: .behindWindow)
    }

    appendIfDistinct(full, kind: .screen)
    return choices
  }
}

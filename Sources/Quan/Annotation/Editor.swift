package import AppKit
import CoreImage

package class Editor: NSView {
  package let environment: AppEnvironment
  package let session: EditorSession
  let screen: CGRect, picker: Bool
  var canvas: Canvas?
  package var scale: CGFloat { canvas?.scale ?? session.document.scale }
  var offset: CGPoint { canvas?.origin ?? .zero }
  var drawingRect: CGRect {
    CGRect(origin: offset, size: CGSize(width: full.width / scale, height: full.height / scale))
  }
  package var image: CGImage { session.document.source }
  package var cursor = CGPoint.zero, start = CGPoint.zero
  package var initial: CGRect?
  package var selection: CGRect? {
    get { session.document.selection }
    set { session.document.selection = newValue }
  }
  var draft: Annotation? {
    get { session.draft }
    set { session.draft = newValue }
  }
  package var marks: [Annotation] {
    get { session.document.annotations }
    set { session.document.annotations = newValue }
  }
  package var tool: AnnotationTool {
    get { session.tool }
    set { session.tool = newValue }
  }
  var lensOptions: LensOptions
  var palette: StylePalette
  var toolbarPrefs: UserDefaults {
    didSet { toolbarConfig = ToolbarConfig.load(from: toolbarPrefs) }
  }
  var toolbarConfig: ToolbarConfig
  weak var sourcePin: Pin?
  package var sourceID: String?
  package var maskTask: Task<Void, Never>?
  var maskInfo: String?
  package var board: BoardMode = .original
  var original: CGImage?
  package var frameStyle: FrameStyle
  var refreshTask: Task<Void, Never>?
  var refreshHeld = false
  var refreshWaiting = false
  var recipe: CaptureRecipe?
  package var displayID: UInt32?
  var aspect: CGFloat?
  var logicalUnits = false
  var nextNumber = 1
  var lasso: Lasso?
  var erasing = false
  var colorPopover: NSPopover?
  var activePopoverKind: StylePopoverKind?
  var popoverDelegate: StylePopoverDelegate?
  var inlineText: InlineTextSession?
  var highlighted: Int?
  var pressedButton: Int?
  var sizeHint: String?
  var sizeHintPreview: (width: CGFloat, rgb: Int)?
  var sizeHintTask: DispatchWorkItem?
  var styleScroll = ScrollStepAccumulator()
  var showHint = false
  var hintTask: DispatchWorkItem?
  var shiftAlone = false
  var pointerInside = false
  var copied = false
  var copyTask: DispatchWorkItem?
  let colorMode: ColorMode
  final class ColorMode { var rgb = false }
  var candidate = 0, moving: SelectionGesture?, resizing = false
  var detectedChoices = [DetectedChoice]()
  package var choices: [CGRect] {
    get { detectedChoices.map(\.rect) }
    set { detectedChoices = newValue.map { DetectedChoice(rect: $0, kind: .region) } }
  }
  private static let axQueue = DispatchQueue(
    label: "\(AppIdentity.bundleIdentifier).ax-detect", qos: .userInitiated)
  private var axWork: DispatchWorkItem?
  private var axDebounce: DispatchWorkItem?
  private var pendingAXLauncher: (() -> Void)?
  private var detectGeneration = 0
  private var axResolvedGeneration = 0
  private var pendingTabStep = 0
  private var pendingTabBaseRect: CGRect?
  private struct RectKey: Hashable {
    let x, y, w, h: Int
    init(_ r: CGRect) {
      x = Int(r.minX.rounded())
      y = Int(r.minY.rounded())
      w = Int(r.width.rounded())
      h = Int(r.height.rounded())
    }
  }
  var axCache = [pid_t: [AXRegionSample]]()
  var axProbedCells = [pid_t: Set<Int64>]()
  private var edgeBoxCache = [Int64: [CGRect]]()
  private var edgeSupportCache = [RectKey: Bool]()
  private var lastDetectedCursor: CGPoint?
  private var currentPrimaryWindowID: CGWindowID?
  private var currentPrimaryRect: CGRect?
  var preferredScope: DetectionScope = .auto
  var preferredWindowID: CGWindowID?
  var preferredAreaRatio: CGFloat?
  var lockedBehindRect: CGRect?
  var lockedAnchor: CGPoint?
  var scrollAccumulator: CGFloat = 0
  package var edges: Edges?
  private var edgeRevision = 0
  var full: CGRect { CGRect(x: 0, y: 0, width: image.width, height: image.height) }
  override package var acceptsFirstResponder: Bool { true }
  override package func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  init(
    _ img: CGImage, _ frame: CGRect, _ color: Bool, mode: ColorMode = ColorMode(),
    document: ImageDocument? = nil, environment: AppEnvironment = .current
  ) {
    self.environment = environment
    self.lensOptions = LensOptions(environment.preferences)
    self.palette = StylePalette(environment.preferences)
    self.toolbarPrefs = environment.preferences
    self.toolbarConfig = ToolbarConfig.load(from: environment.preferences)
    self.frameStyle = FrameStyle(environment.preferences)
    colorMode = mode

    screen = frame
    session = EditorSession(
      document ?? ImageDocument(source: img, scale: CGFloat(img.width) / frame.width))
    picker = color
    super.init(frame: CGRect(origin: .zero, size: frame.size))
    addTrackingArea(
      NSTrackingArea(
        rect: bounds,
        options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self,
        userInfo: nil))
    if let document {
      canvas = Canvas(image: full.size, frame: bounds, scale: document.scale)
      selection = document.selection ?? full
      detectedChoices = [DetectedChoice(rect: full, kind: .screen)]
      return
    }
    let loc = NSEvent.mouseLocation
    cursor = CGPoint(x: (loc.x - frame.minX) * scale, y: (loc.y - frame.minY) * scale)
    pointerInside = frame.contains(loc)
    rebuildEdges(img)
  }
  func rebuildEdges(_ img: CGImage) {
    edges = nil
    edgeRevision += 1
    let current = edgeRevision
    axCache.removeAll()
    axProbedCells.removeAll()
    edgeBoxCache.removeAll()
    edgeSupportCache.removeAll()
    axDebounce?.cancel()
    axDebounce = nil
    pendingAXLauncher = nil
    if !picker {
      detect()
    } else {
      detectedChoices = [DetectedChoice(rect: full, kind: .screen)]
      return
    }
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let edges = Edges(img)
      DispatchQueue.main.async { [weak self = self] in
        guard self?.edgeRevision == current else { return }
        self?.edges = edges
        self?.edgeBoxCache.removeAll()
        self?.edgeSupportCache.removeAll()
        if let self, self.lockedAnchor == nil && self.selection == nil {
          self.detect(preserveScope: self.preferredScope != .auto)
          self.needsDisplay = true
        }
      }
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  deinit { NotificationCenter.default.removeObserver(self) }
  override package func viewDidMoveToWindow() {
    NotificationCenter.default.removeObserver(
      self, name: NSWindow.didResignKeyNotification, object: nil)
    NotificationCenter.default.removeObserver(
      self, name: .captureToolbarDidChange, object: nil)
    guard let window else {
      axDebounce?.cancel()
      axDebounce = nil
      pendingAXLauncher = nil
      axWork?.cancel()
      axWork = nil
      axCache.removeAll()
      axProbedCells.removeAll()
      edgeBoxCache.removeAll()
      edgeSupportCache.removeAll()
      cancelInlineText()
      closeColorPicker()
      clearSizeHint()
      stopRefresh()
      return
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(stopRefresh), name: NSWindow.didResignKeyNotification,
      object: window)
    NotificationCenter.default.addObserver(
      self, selector: #selector(reloadToolbarConfig), name: .captureToolbarDidChange, object: nil)
    window.makeFirstResponder(self)
  }
  override package func keyUp(with e: NSEvent) {
    guard e.keyCode == 96 else {
      super.keyUp(with: e)
      return
    }
    releaseRefresh()
  }
  override package func mouseEntered(with event: NSEvent) {
    window?.makeKey()
    mouseMoved(with: event)
  }
  func point(_ e: NSEvent) -> CGPoint {
    let p = e.locationInWindow
    return CGPoint(
      x: Rules.coordinate(position: p.x - offset.x, scale: scale, bound: full.width),
      y: Rules.coordinate(position: p.y - offset.y, scale: scale, bound: full.height))
  }

  func cellKey(for point: CGPoint) -> Int64 {
    let cellSize = max(8, 8 * scale)
    let cx = Int64(floor(point.x / cellSize))
    let cy = Int64(floor(point.y / cellSize))
    return (cx << 32) ^ (cy & 0xFFFF_FFFF)
  }

  private func resetPreferredScope() {
    preferredScope = .auto
    preferredWindowID = nil
    preferredAreaRatio = nil
    lockedBehindRect = nil
  }

  private func updateScopeFromChoice() {
    preferredWindowID = currentPrimaryWindowID
    let choice = hoverChoice
    switch choice.kind {
    case .window, .floating, .menuBar, .widget:
      preferredScope = .window
      preferredAreaRatio = nil
      lockedBehindRect = nil
    case .scrollArea, .region, .visual:
      preferredScope = .container
      if let win = currentPrimaryRect, win.width > 0, win.height > 0 {
        preferredAreaRatio = (choice.rect.width * choice.rect.height) / (win.width * win.height)
      } else {
        preferredAreaRatio = nil
      }
      lockedBehindRect = nil
    case .element:
      preferredScope = .element
      preferredAreaRatio = nil
      lockedBehindRect = nil
    case .behindWindow:
      preferredScope = .behindWindow
      preferredAreaRatio = nil
      lockedBehindRect = choice.rect
    case .screen:
      preferredScope = .screen
      preferredAreaRatio = nil
      lockedBehindRect = nil
    }
  }

  private func mergeAXSamples(_ fresh: [AXRegionSample], for pid: pid_t) {
    let tol = max(3, 4 * scale)
    var cached = axCache[pid] ?? []
    for sample in fresh {
      if let idx = cached.firstIndex(where: {
        $0.role == sample.role && RegionDetector.nearlyEqual($0.rect, sample.rect, tolerance: tol)
      }) {
        cached[idx] = sample
      } else {
        cached.append(sample)
      }
    }
    if cached.count > 80 {
      cached = Array(cached.suffix(80))
    }
    axCache[pid] = cached
  }

  private func cachedEdgeBoxes(
    at point: CGPoint, windowID: CGWindowID?, clip: CGRect?
  ) -> [CGRect] {
    guard let edges else { return [] }
    let key =
      cellKey(for: point)
      ^ (Int64(windowID ?? 0) &* Int64(bitPattern: 0x9E37_79B9_7F4A_7C15))
    if let hit = edgeBoxCache[key] { return hit }
    let boxes = edges.boxes(point, in: clip)
    if edgeBoxCache.count >= 512 { edgeBoxCache.removeAll() }
    edgeBoxCache[key] = boxes
    return boxes
  }

  private func enrichedSamples(_ raw: [AXRegionSample]) -> [AXRegionSample] {
    guard let edges else { return raw }
    return raw.map { sample in
      if sample.edgeConfirmed { return sample }
      let key = RectKey(sample.rect)
      let confirmed: Bool
      if let cached = edgeSupportCache[key] {
        confirmed = cached
      } else {
        let value = edges.hasEdgeSupport(for: sample.rect)
        if edgeSupportCache.count >= 512 { edgeSupportCache.removeAll() }
        edgeSupportCache[key] = value
        confirmed = value
      }
      return AXRegionSample(
        rect: sample.rect, role: sample.role, subrole: sample.subrole, edgeConfirmed: confirmed)
    }
  }

  nonisolated private static func fetchAXAttributes(_ element: AXUIElement) -> (
    frame: CGRect?, role: String, subrole: String, parent: AXUIElement?
  ) {
    let attrs =
      [
        kAXPositionAttribute, kAXSizeAttribute, kAXRoleAttribute, kAXSubroleAttribute,
        kAXParentAttribute,
      ] as CFArray
    var valuesRef: CFArray?
    guard
      AXUIElementCopyMultipleAttributeValues(element, attrs, [], &valuesRef) == .success,
      let values = valuesRef as? [AnyObject], values.count == 5
    else {
      return (nil, "", "", nil)
    }
    var origin = CGPoint.zero
    var size = CGSize.zero
    let frame: CGRect?
    if CFGetTypeID(values[0]) == AXValueGetTypeID(),
      CFGetTypeID(values[1]) == AXValueGetTypeID(),
      AXValueGetValue(values[0] as! AXValue, .cgPoint, &origin),
      AXValueGetValue(values[1] as! AXValue, .cgSize, &size)
    {
      frame = CGRect(origin: origin, size: size)
    } else {
      frame = nil
    }
    let role = values[2] as? String ?? ""
    let subrole = values[3] as? String ?? ""
    let parent: AXUIElement? =
      CFGetTypeID(values[4]) == AXUIElementGetTypeID() ? (values[4] as! AXUIElement) : nil
    return (frame, role, subrole, parent)
  }

  package func detect(immediateAX: Bool = false, preserveScope: Bool = false) {
    axDebounce?.cancel()
    axDebounce = nil
    pendingAXLauncher = nil
    axWork?.cancel()
    axWork = nil
    pendingTabStep = 0
    pendingTabBaseRect = nil
    lockedAnchor = nil
    detectGeneration += 1
    let generation = detectGeneration
    // Capture creates one editor per display, all initialized with the same global pointer.
    guard full.contains(cursor) else {
      resetPreferredScope()
      currentPrimaryWindowID = nil
      currentPrimaryRect = nil
      lastDetectedCursor = nil
      detectedChoices = [DetectedChoice(rect: full, kind: .screen)]
      candidate = 0
      axResolvedGeneration = generation
      return
    }
    if !preserveScope {
      resetPreferredScope()
    }
    let revision = edgeRevision
    let top = NSScreen.screens.first?.frame.maxY ?? screen.maxY
    let pos = CGPoint(x: cursor.x / scale + screen.minX, y: top - screen.minY - cursor.y / scale)
    let screen = self.screen
    let scale = self.scale
    let full = self.full
    func local(_ r: CGRect) -> CGRect {
      CGRect(
        x: (r.minX - screen.minX) * scale, y: (top - r.maxY - screen.minY) * scale,
        width: r.width * scale, height: r.height * scale
      ).integral.intersection(full)
    }
    let preferScroll = environment.agent.afterSelection == .scroll
    let snapshot: [DetectedWindow] =
      environment.agent.detectedWindows.isEmpty
      ? environment.agent.windows.map {
        DetectedWindow(pid: $0.pid, windowID: $0.window, layer: 0, bounds: $0.bounds, kind: .window)
      }
      : environment.agent.detectedWindows
    let resolved = RegionDetector.windows(at: pos, in: snapshot)
    if preserveScope && resolved.primary?.windowID != preferredWindowID {
      resetPreferredScope()
    }
    currentPrimaryWindowID = resolved.primary?.windowID
    let primaryLocal = resolved.primaryBounds.map(local)
    currentPrimaryRect = primaryLocal
    lastDetectedCursor = cursor
    let auxLocal = resolved.auxSubRect.map(local)
    let behindLocal = resolved.behind.map { local($0.bounds) }
    let edgeBoxes =
      preferScroll
      ? [] : cachedEdgeBoxes(at: cursor, windowID: resolved.primary?.windowID, clip: primaryLocal)

    let cachedSamples: [AXRegionSample]
    if let primary = resolved.primary, primary.kind != .menuBar {
      let matching = (axCache[primary.pid] ?? []).filter { $0.rect.contains(cursor) }.sorted {
        ($0.rect.width * $0.rect.height) < ($1.rect.width * $1.rect.height)
      }
      cachedSamples = enrichedSamples(matching)
    } else {
      cachedSamples = []
    }

    let visualControls: [CGRect]
    if !PrivacyPane.supportsAX, let primaryLocal, !edgeBoxes.isEmpty {
      visualControls = edges?.compactControls(in: edgeBoxes, window: primaryLocal, scale: scale) ?? []
    } else {
      visualControls = []
    }
    let initialPlan = RegionDetector.plan(
      cursor: cursor, full: full, scale: scale, preferScroll: preferScroll,
      primaryKind: resolved.primary?.kind, primaryRect: primaryLocal, auxSubRect: auxLocal,
      behindRects: behindLocal, axSamples: cachedSamples, edgeBoxes: edgeBoxes, visualControls: visualControls,
      scope: preferredScope, preferredAreaRatio: preferredAreaRatio,
      lockedBehindRect: lockedBehindRect)
    detectedChoices = initialPlan.choices
    candidate = initialPlan.defaultIndex

    guard let primary = resolved.primary, primary.kind != .menuBar, PrivacyPane.accessibilityTrusted else {
      axResolvedGeneration = generation
      return
    }
    let pid = primary.pid
    let old = cursor
    let cell = cellKey(for: old)
    if !immediateAX && axProbedCells[pid]?.contains(cell) == true {
      axResolvedGeneration = generation
      return
    }

    let launchProbe: () -> Void = { [weak self] in
      guard let self, self.detectGeneration == generation, self.edgeRevision == revision else {
        return
      }
      let work = DispatchWorkItem { [weak self] in
        let target = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(target, 0.15)
        var element: AXUIElement?
        guard
          AXUIElementCopyElementAtPosition(target, Float(pos.x), Float(pos.y), &element)
            == .success,
          let el = element
        else {
          DispatchQueue.main.async { [weak self] in
            guard let self, self.detectGeneration == generation else { return }
            self.axResolvedGeneration = generation
          }
          return
        }
        var samples = [AXRegionSample]()
        var current = el
        for _ in 0..<36 {
          AXUIElementSetMessagingTimeout(current, 0.08)
          let info = Self.fetchAXAttributes(current)
          if let frame = info.frame {
            let r = local(frame)
            if !r.isEmpty && r.contains(old) {
              samples.append(AXRegionSample(rect: r, role: info.role, subrole: info.subrole))
            }
          }
          if info.role == kAXWindowRole || info.role == kAXApplicationRole { break }
          guard let next = info.parent else { break }
          current = next
        }
        DispatchQueue.main.async { [weak self] in
          guard let self, self.edgeRevision == revision, self.detectGeneration == generation,
            self.selection == nil
          else { return }
          self.axResolvedGeneration = generation
          self.axProbedCells[pid, default: []].insert(cell)
          let activeSamples = self.enrichedSamples(samples)
          self.mergeAXSamples(activeSamples, for: pid)
          let updatedBoxes =
            preferScroll
            ? [] : self.cachedEdgeBoxes(at: old, windowID: primary.windowID, clip: primaryLocal)

          if self.pendingTabStep != 0 {
            let fullPlan = RegionDetector.plan(
              cursor: old, full: full, scale: scale, preferScroll: preferScroll,
              primaryKind: primary.kind, primaryRect: primaryLocal, auxSubRect: auxLocal,
              behindRects: behindLocal, axSamples: activeSamples, edgeBoxes: updatedBoxes)
            let count = fullPlan.choices.count
            guard count > 0 else { return }
            let baseIdx =
              self.pendingTabBaseRect.flatMap { rect in
                fullPlan.choices.firstIndex(where: {
                  RegionDetector.nearlyEqual($0.rect, rect, tolerance: max(3, 4 * scale))
                })
              } ?? fullPlan.defaultIndex
            let step = self.pendingTabStep
            self.pendingTabStep = 0
            self.pendingTabBaseRect = nil
            self.detectedChoices = fullPlan.choices
            self.candidate = ((baseIdx + step) % count + count) % count
            self.lockedAnchor = old
            self.updateScopeFromChoice()
            self.needsDisplay = true
            return
          }

          let updatedPlan = RegionDetector.plan(
            cursor: old, full: full, scale: scale, preferScroll: preferScroll,
            primaryKind: primary.kind, primaryRect: primaryLocal, auxSubRect: auxLocal,
            behindRects: behindLocal, axSamples: activeSamples, edgeBoxes: updatedBoxes,
            scope: self.preferredScope, preferredAreaRatio: self.preferredAreaRatio,
            lockedBehindRect: self.lockedBehindRect)
          guard !updatedPlan.choices.isEmpty else { return }
          let previousRect = self.hover
          if self.lockedAnchor == nil {
            self.detectedChoices = updatedPlan.choices
            self.candidate = updatedPlan.defaultIndex
          } else if let idx = updatedPlan.choices.firstIndex(where: {
            RegionDetector.nearlyEqual($0.rect, previousRect, tolerance: max(3, 4 * scale))
          }) {
            self.detectedChoices = updatedPlan.choices
            self.candidate = idx
          }
          self.needsDisplay = true
        }
      }
      self.axWork = work
      Self.axQueue.async(execute: work)
    }

    if immediateAX {
      launchProbe()
    } else {
      pendingAXLauncher = launchProbe
      let debounce = DispatchWorkItem { [weak self] in
        guard let self, self.detectGeneration == generation, self.edgeRevision == revision else {
          return
        }
        let launcher = self.pendingAXLauncher
        self.axDebounce = nil
        self.pendingAXLauncher = nil
        launcher?()
      }
      axDebounce = debounce
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(22), execute: debounce)
    }
  }
  func cycleCandidate(step: Int, clearSelection: Bool = false) {
    if clearSelection && selection != nil {
      selection = nil
      if lastDetectedCursor == nil || lastDetectedCursor!.distance(cursor) > 4 * scale {
        detect(immediateAX: true, preserveScope: false)
      }
    }
    guard !detectedChoices.isEmpty else { return }
    if axResolvedGeneration != detectGeneration, pendingAXLauncher != nil || axWork != nil {
      if pendingTabBaseRect == nil { pendingTabBaseRect = hover }
      pendingTabStep += step
      if let launcher = pendingAXLauncher {
        axDebounce?.cancel()
        axDebounce = nil
        pendingAXLauncher = nil
        launcher()
      }
    }
    let count = detectedChoices.count
    candidate = ((candidate + step) % count + count) % count
    lockedAnchor = cursor
    updateScopeFromChoice()
    needsDisplay = true
  }
  var hoverChoice: DetectedChoice {
    detectedChoices.indices.contains(candidate)
      ? detectedChoices[candidate] : DetectedChoice(rect: full, kind: .screen)
  }
  package var hover: CGRect { hoverChoice.rect }
  var bar: CGRect {
    let r = selection ?? hover
    let width = min(toolbarLayout.totalWidth, bounds.width)
    if canvas != nil { return CGRect(x: bounds.midX - width / 2, y: 50, width: width, height: 38) }
    return CGRect(
      x: max(0, min(bounds.width - width, r.maxX / scale - width)),
      y: r.minY / scale > 48 ? r.minY / scale - 44 : min(bounds.height - 40, r.maxY / scale + 6),
      width: width, height: 38)
  }
  override package func rightMouseDown(with e: NSEvent) {
    if barVisible, bar.contains(e.locationInWindow) {
      toolbarContextMenu().popUp(positioning: nil, at: e.locationInWindow, in: self)
      return
    }
    super.rightMouseDown(with: e)
  }
  override package func mouseExited(with e: NSEvent) { handleMouseExited(with: e) }
  override package func mouseMoved(with e: NSEvent) { handleMouseMoved(with: e) }
  override package func mouseDown(with e: NSEvent) { handleMouseDown(with: e) }
  override package func scrollWheel(with e: NSEvent) { handleScrollWheel(with: e) }
  override package func mouseDragged(with e: NSEvent) { handleMouseDragged(with: e) }
  override package func mouseUp(with e: NSEvent) { handleMouseUp(with: e) }
  override package func flagsChanged(with e: NSEvent) { handleFlagsChanged(with: e) }
  override package func keyDown(with e: NSEvent) { handleKeyDown(with: e) }
  override package func draw(_ dirty: NSRect) { drawEditor(dirty) }

  func rendered() -> CGImage? { session.rendered() }
  package func crop() -> CGImage? { session.crop(selection ?? hover) }

}

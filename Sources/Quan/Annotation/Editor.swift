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
  private var detectGeneration = 0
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
        if self?.candidate == 0 && self?.lockedAnchor == nil && self?.selection == nil {
          self?.detect()
          self?.needsDisplay = true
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
      axWork?.cancel()
      axWork = nil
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
  package func detect(immediateAX: Bool = false) {
    axWork?.cancel()
    axWork = nil
    lockedAnchor = nil
    candidate = 0
    detectGeneration += 1
    let generation = detectGeneration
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
    let primaryLocal = resolved.primaryBounds.map(local)
    let auxLocal = resolved.auxSubRect.map(local)
    let behindLocal = resolved.behind.map { local($0.bounds) }
    let edgeBox = preferScroll ? nil : edges?.box(cursor)
    detectedChoices = RegionDetector.buildChoices(
      cursor: cursor, full: full, scale: scale, preferScroll: preferScroll,
      primaryKind: resolved.primary?.kind, primaryRect: primaryLocal, auxSubRect: auxLocal,
      behindRects: behindLocal, axSamples: [], edgeBox: edgeBox)

    guard let primary = resolved.primary, primary.kind != .menuBar, AXIsProcessTrusted() else {
      return
    }
    let pid = primary.pid
    let old = cursor
    let work = DispatchWorkItem { [weak self] in
      let target = AXUIElementCreateApplication(pid)
      AXUIElementSetMessagingTimeout(target, 0.08)
      var element: AXUIElement?
      guard
        AXUIElementCopyElementAtPosition(target, Float(pos.x), Float(pos.y), &element) == .success,
        let el = element
      else { return }
      var samples = [AXRegionSample]()
      var current = el
      for _ in 0..<(preferScroll ? 14 : 10) {
        if let frame = current.captureFrame {
          let r = local(frame)
          if !r.isEmpty && r.contains(old) {
            var roleRef: CFTypeRef?
            let role =
              AXUIElementCopyAttributeValue(current, kAXRoleAttribute as CFString, &roleRef)
                == .success ? (roleRef as? String ?? "") : ""
            samples.append(AXRegionSample(rect: r, role: role))
          }
        }
        var parent: CFTypeRef?
        guard
          AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent)
            == .success, let parent, CFGetTypeID(parent) == AXUIElementGetTypeID()
        else { break }
        current = parent as! AXUIElement
      }
      DispatchQueue.main.async { [weak self] in
        guard let self, self.edgeRevision == revision, self.detectGeneration == generation,
          self.selection == nil
        else { return }
        let previousRect = self.hover
        let updated = RegionDetector.buildChoices(
          cursor: old, full: full, scale: scale, preferScroll: preferScroll,
          primaryKind: primary.kind, primaryRect: primaryLocal, auxSubRect: auxLocal,
          behindRects: behindLocal, axSamples: samples,
          edgeBox: preferScroll ? nil : self.edges?.box(old))
        guard !updated.isEmpty else { return }
        if self.candidate == 0 {
          self.detectedChoices = updated
        } else if let idx = updated.firstIndex(where: {
          RegionDetector.nearlyEqual($0.rect, previousRect, tolerance: max(3, 4 * scale))
        }) {
          self.detectedChoices = updated
          self.candidate = idx
        }
        self.needsDisplay = true
      }
    }
    axWork = work
    if immediateAX {
      Self.axQueue.async(execute: work)
    } else {
      Self.axQueue.asyncAfter(deadline: .now() + .milliseconds(35), execute: work)
    }
  }
  func cycleCandidate(step: Int, clearSelection: Bool = false) {
    guard !detectedChoices.isEmpty else { return }
    let count = detectedChoices.count
    candidate = ((candidate + step) % count + count) % count
    lockedAnchor = cursor
    if clearSelection { selection = nil }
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

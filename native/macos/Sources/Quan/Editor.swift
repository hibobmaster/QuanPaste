import AppKit
import CoreImage
import QuanPasteCore

class Editor: NSView {
  let session: EditorSession
  let screen: CGRect, picker: Bool
  var canvas: Canvas?
  var scale: CGFloat { canvas?.scale ?? session.document.scale }
  var offset: CGPoint { canvas?.origin ?? .zero }
  var drawingRect: CGRect {
    CGRect(origin: offset, size: CGSize(width: full.width / scale, height: full.height / scale))
  }
  var image: CGImage { session.document.source }
  var cursor = CGPoint.zero, start = CGPoint.zero
  var initial: CGRect?
  var selection: CGRect? {
    get { session.document.selection }
    set { session.document.selection = newValue }
  }
  var draft: Annotation? {
    get { session.draft }
    set { session.draft = newValue }
  }
  var marks: [Annotation] {
    get { session.document.annotations }
    set { session.document.annotations = newValue }
  }
  var tool: AnnotationTool {
    get { session.tool }
    set { session.tool = newValue }
  }
  var lensOptions = LensOptions()
  var palette = StylePalette()
  var toolbarPrefs: UserDefaults = defaults {
    didSet { toolbarConfig = ToolbarConfig.load(from: toolbarPrefs) }
  }
  var toolbarConfig: ToolbarConfig = ToolbarConfig.load()
  weak var sourcePin: Pin?
  var sourceID: String?
  var maskTask: Task<Void, Never>?
  var maskInfo: String?
  var board: BoardMode = .original
  var original: CGImage?
  var frameStyle = FrameStyle()
  var refreshTask: Task<Void, Never>?
  var refreshHeld = false
  var refreshWaiting = false
  var recipe: CaptureRecipe?
  var displayID: UInt32?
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
  private var pressedButton: Int?
  var sizeHint: String?
  var sizeHintPreview: (width: CGFloat, rgb: Int)?
  var sizeHintTask: DispatchWorkItem?
  var styleScroll = ScrollStepAccumulator()
  var showHint = false
  var hintTask: DispatchWorkItem?
  private var shiftAlone = false
  var pointerInside = false
  private var copied = false
  private var copyTask: DispatchWorkItem?
  let colorMode: ColorMode
  final class ColorMode { var rgb = false }
  var candidate = 0, moving: SelectionGesture?, resizing = false
  var detectedChoices = [DetectedChoice]()
  var choices: [CGRect] {
    get { detectedChoices.map(\.rect) }
    set { detectedChoices = newValue.map { DetectedChoice(rect: $0, kind: .region) } }
  }
  private static let axQueue = DispatchQueue(
    label: "com.bobmaster.quanpaste.ax-detect", qos: .userInitiated)
  private var axWork: DispatchWorkItem?
  private var detectGeneration = 0
  private var lockedAnchor: CGPoint?
  private var scrollAccumulator: CGFloat = 0
  var edges: Edges?
  private var edgeRevision = 0
  var full: CGRect { CGRect(x: 0, y: 0, width: image.width, height: image.height) }
  private var resizeMargin: CGFloat { (canvas != nil ? 9 : 6) * scale }
  private func isOnResizeEdge(_ r: CGRect, at p: CGPoint) -> Bool {
    r.insetBy(dx: -resizeMargin, dy: -resizeMargin).contains(p)
      && !r.insetBy(dx: resizeMargin, dy: resizeMargin).contains(p)
  }
  private func updateResizeCursor(at windowPoint: CGPoint) {
    guard let canvas, let r = selection, button(at: windowPoint) == nil,
      canvas.viewport.insetBy(dx: -10, dy: -10).contains(windowPoint),
      drawingRect.insetBy(dx: -10, dy: -10).contains(windowPoint)
    else {
      if canvas != nil { NSCursor.arrow.set() }
      return
    }
    let p = CGPoint(
      x: Rules.shared.coordinate(position: windowPoint.x - offset.x, scale: scale, bound: full.width),
      y: Rules.shared.coordinate(
        position: windowPoint.y - offset.y, scale: scale, bound: full.height))
    guard isOnResizeEdge(r, at: p) else {
      NSCursor.arrow.set()
      return
    }
    let hitX = abs(p.x - r.minX) <= resizeMargin || abs(p.x - r.maxX) <= resizeMargin
    let hitY = abs(p.y - r.minY) <= resizeMargin || abs(p.y - r.maxY) <= resizeMargin
    if hitX && !hitY {
      NSCursor.resizeLeftRight.set()
    } else if hitY && !hitX {
      NSCursor.resizeUpDown.set()
    } else {
      NSCursor.crosshair.set()
    }
  }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  init(
    _ img: CGImage, _ frame: CGRect, _ color: Bool, mode: ColorMode = ColorMode(),
    document: ImageDocument? = nil
  ) {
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
  override func viewDidMoveToWindow() {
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
  override func keyUp(with e: NSEvent) {
    guard e.keyCode == 96 else {
      super.keyUp(with: e)
      return
    }
    releaseRefresh()
  }
  override func mouseEntered(with event: NSEvent) {
    window?.makeKey()
    mouseMoved(with: event)
  }
  func point(_ e: NSEvent) -> CGPoint {
    let p = e.locationInWindow
    return CGPoint(
      x: Rules.shared.coordinate(position: p.x - offset.x, scale: scale, bound: full.width),
      y: Rules.shared.coordinate(position: p.y - offset.y, scale: scale, bound: full.height))
  }
  func detect(immediateAX: Bool = false) {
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
    let preferScroll = app.afterSelection == .scroll
    let snapshot: [DetectedWindow] =
      app.detectedWindows.isEmpty
      ? app.windows.map {
        DetectedWindow(pid: $0.pid, windowID: $0.window, layer: 0, bounds: $0.bounds, kind: .window)
      }
      : app.detectedWindows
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
  var hover: CGRect { hoverChoice.rect }
  var bar: CGRect {
    let r = selection ?? hover
    let width = min(toolbarLayout.totalWidth, bounds.width)
    if canvas != nil { return CGRect(x: bounds.midX - width / 2, y: 50, width: width, height: 38) }
    return CGRect(
      x: max(0, min(bounds.width - width, r.maxX / scale - width)),
      y: r.minY / scale > 48 ? r.minY / scale - 44 : min(bounds.height - 40, r.maxY / scale + 6),
      width: width, height: 38)
  }
  override func rightMouseDown(with e: NSEvent) {
    if barVisible, bar.contains(e.locationInWindow) {
      toolbarContextMenu().popUp(positioning: nil, at: e.locationInWindow, in: self)
      return
    }
    super.rightMouseDown(with: e)
  }
  override func mouseExited(with e: NSEvent) {
    pointerInside = false
    shiftAlone = false
    clearSizeHint()
    hoverButton(nil)
    needsDisplay = true
  }
  override func mouseMoved(with e: NSEvent) {
    pointerInside = true
    hoverButton(button(at: e.locationInWindow))
    cursor = point(e)
    if draft?.tool == .polyline, let n = draft?.points.count, n > 1 {
      draft?.points[n - 1] = cursor
    }
    if selection == nil && canvas == nil {
      if let anchor = lockedAnchor,
        cursor.distance(anchor) <= 10 * scale,
        hover.insetBy(dx: -4 * scale, dy: -4 * scale).contains(cursor)
      {
        // Preserve the user's Tab/scroll-wheel candidate through natural hand micro-jitter.
      } else {
        detect()
      }
    }
    updateResizeCursor(at: e.locationInWindow)
    if tool == .text, inlineText == nil {
      let wp = e.locationInWindow
      let onEdge = canvas != nil && selection.map { isOnResizeEdge($0, at: cursor) } == true
      let overControl =
        button(at: wp) != nil || styleLayout().contains(where: { $0.1.contains(wp) })
      let inSelection = selection?.contains(cursor) == true
      if inSelection && !onEdge && !overControl {
        NSCursor.iBeam.set()
      } else if canvas == nil {
        NSCursor.arrow.set()
      }
    }
    needsDisplay = true
  }
  override func mouseDown(with e: NSEvent) {
    guard !app.busy, maskTask == nil else { return }
    clearSizeHint()
    shiftAlone = false
    start = point(e)
    cursor = start
    if picker {
      window?.makeKey()
      copyColor()
      return
    }
    if let r = selection {
      if pressStyle(at: e.locationInWindow) { return }
      closeColorPicker()
      if let i = button(at: e.locationInWindow) {
        if i == -1 || CaptureTool.all[i].action == .region {
          performTool(i)
        } else {
          // Defer non-menu toolbar actions (especially scrolling capture) to mouseUp so closing
          // the overlay never leaks a stray mouseUp onto underlying windows and steals focus.
          pressedButton = i
        }
        return
      }
      if inlineText != nil {
        if tool == .text, r.contains(start),
          let hitMark = marks.last(where: {
            $0.id != inlineText?.editingID && $0.tool == .text
              && $0.hit(start, scale: session.document.scale)
          })
        {
          commitInlineText()
          beginInlineText(editing: hitMark)
          return
        }
        commitInlineText()
        return
      }
      window?.makeKey()
      if let canvas {
        // Allow grabbing selection edges/handles that sit flush against the image or viewport border.
        let hitViewport = canvas.viewport.insetBy(dx: -10, dy: -10)
        let hitDrawing = drawingRect.insetBy(dx: -10, dy: -10)
        guard hitViewport.contains(e.locationInWindow), hitDrawing.contains(e.locationInWindow)
        else { return }
        if tool == .move
          && selectMark(
            at: start, extending: e.modifierFlags.contains(.shift), doubleClick: e.clickCount > 1)
        {
          return
        }
        if isOnResizeEdge(r, at: start) {
          initial = r
          resizing = true
          return
        }
        guard canvas.viewport.contains(e.locationInWindow), drawingRect.contains(e.locationInWindow)
        else { return }
      }
      if tool == .move && r.contains(start) && e.modifierFlags.contains(.option) {
        lasso = Lasso(points: [start], extending: e.modifierFlags.contains(.shift))
        needsDisplay = true
        return
      }
      if tool != .move && r.contains(start) {
        if tool == .eraser && style.region(for: tool) == .standard {
          erasing = true
          session.checkpoint()
          erase(at: start)
          return
        }
        if tool == .polyline {
          if draft == nil {
            session.lastCommittedID = nil
            draft = Annotation(tool: tool, points: [start, start], style: style)
          } else if e.clickCount > 1 {
            finishPolyline()
          } else {
            if let count = draft?.points.count, count > 0 { draft?.points[count - 1] = start }
            draft?.points.append(start)
          }
          return
        }
        if tool == .text {
          if let hitMark = marks.last(where: {
            $0.tool == .text && $0.hit(start, scale: session.document.scale)
          }) {
            beginInlineText(editing: hitMark)
          } else {
            beginInlineText(at: start)
          }
          return
        }
        session.lastCommittedID = nil
        draft = Annotation(tool: tool, points: [start], style: style)
        if tool == .number {
          draft?.text = String(nextNumber)
          nextNumber += 1
          commit()
        }
        return
      }
      if tool == .move
        && selectMark(
          at: start, extending: e.modifierFlags.contains(.shift), doubleClick: e.clickCount > 1)
      {
        return
      }
      if r.insetBy(dx: -resizeMargin, dy: -resizeMargin).contains(start) {
        initial = r
        resizing = !r.insetBy(dx: resizeMargin, dy: resizeMargin).contains(start)
        return
      }
      if canvas != nil { return }
      marks = []
      session.lastCommittedID = nil
      session.undo = []
      session.redo = []
    }
    selection = nil
    initial = .zero
  }
  func finishPolyline() {
    guard draft?.tool == .polyline else { return }
    draft?.points.removeLast()
    if (draft?.points.count ?? 0) > 1 { commit() } else { draft = nil }
    needsDisplay = true
  }
  func erase(at p: CGPoint) {
    if let index = marks.lastIndex(where: { $0.hit(p, scale: session.document.scale) }) {
      let erased = marks.remove(at: index)
      if erased.tool == .redact { maskInfo = reviewLabel() }
      needsDisplay = true
    }
  }
  override func scrollWheel(with e: NSEvent) {
    if let (cell, _) = styleLayout().first(where: { $0.1.contains(e.locationInWindow) }) {
      if let target = cell.scrollTarget {
        let steps = styleScroll.steps(
          deltaY: e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas,
          phase: e.phase, momentum: e.momentumPhase, threshold: target.threshold)
        adjustStyle(target, steps: steps, showHUD: canvas == nil)
      }
      return
    }
    if var canvas, e.locationInWindow.y >= canvas.viewport.minY {
      if e.modifierFlags.contains(.command) {
        canvas.zoom(
          by: exp(max(-0.25, min(0.25, e.scrollingDeltaY * 0.03))), at: e.locationInWindow)
      } else {
        let factor: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 18
        canvas.origin.y -= e.scrollingDeltaY * factor
        canvas.origin.x += e.scrollingDeltaX * factor
        canvas.clamp()
      }
      self.canvas = canvas
      syncInlineTextOverlay()
      needsDisplay = true
      return
    }
    if selection == nil, !picker, !detectedChoices.isEmpty, e.scrollingDeltaY != 0 {
      if !e.momentumPhase.isEmpty { return }
      if e.hasPreciseScrollingDeltas {
        if e.phase == .began { scrollAccumulator = 0 }
        scrollAccumulator += e.scrollingDeltaY
        if abs(scrollAccumulator) >= 24 {
          let step = scrollAccumulator > 0 ? -1 : 1
          scrollAccumulator = 0
          cycleCandidate(step: step)
        }
        if e.phase == .ended || e.phase == .cancelled { scrollAccumulator = 0 }
      } else {
        cycleCandidate(step: e.scrollingDeltaY > 0 ? -1 : 1)
      }
      return
    }
    if barVisible, canvas == nil, colorPopover?.isShown != true,
      initial == nil, moving == nil, draft == nil, lasso == nil, !erasing,
      let target = primaryScrollTarget
    {
      let steps = styleScroll.steps(
        deltaY: e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas,
        phase: e.phase, momentum: e.momentumPhase, threshold: target.threshold)
      adjustStyle(target, steps: steps, showHUD: true)
    }
  }
  override func mouseDragged(with e: NSEvent) {
    if pressedButton != nil {
      hoverButton(button(at: e.locationInWindow))
      return
    }
    guard !app.busy, maskTask == nil else { return }
    cursor = point(e)
    let dx = cursor.x - start.x
    let dy = cursor.y - start.y
    if let last = lasso?.points.last {
      if last.distance(cursor) >= scale {
        lasso?.points.append(cursor)
        needsDisplay = true
      }
      return
    }
    if erasing {
      erase(at: cursor)
      return
    }
    if let current = draft {
      if current.stroke {
        draft?.points.append(cursor)
      } else if current.tool != .polyline {
        draft?.points = [start, cursor]
      }
    } else if let gesture = moving {
      marks = gesture.apply(to: cursor)
    } else if let r = initial {
      if r.isEmpty {
        // Require a 4pt drag before converting a window-select click into a manual drag box
        // so minor mouse movement while clicking never creates a tiny 2x2 selection.
        if hypot(dx, dy) >= 4 * scale {
          selection = Annotation(tool: .move, points: [start, cursor]).box
        }
      } else if resizing {
        var a = r.origin
        var b = CGPoint(x: r.maxX, y: r.maxY)
        if abs(start.x - a.x) <= resizeMargin { a.x = cursor.x }
        if abs(start.y - a.y) <= resizeMargin { a.y = cursor.y }
        if abs(start.x - b.x) <= resizeMargin { b.x = cursor.x }
        if abs(start.y - b.y) <= resizeMargin { b.y = cursor.y }
        selection = Annotation(tool: .move, points: [a, b]).box
      } else {
        selection = shift(r, dx, dy)
      }
      if let aspect, let selection, r.isEmpty || resizing {
        let fixed =
          r.isEmpty
          ? start
          : CGPoint(x: start.x < r.midX ? r.maxX : r.minX, y: start.y < r.midY ? r.maxY : r.minY)
        self.selection = CaptureRegion.constrained(
          selection, aspect: aspect, in: full, anchor: fixed)
      }
    }
    needsDisplay = true
  }
  func shift(_ r: CGRect, _ dx: CGFloat, _ dy: CGFloat) -> CGRect {
    r.offsetBy(
      dx: min(full.maxX - r.maxX, max(-r.minX, dx)), dy: min(full.maxY - r.maxY, max(-r.minY, dy)))
  }
  func commit() {
    let addingMask = draft?.tool == .redact
    session.commit()
    if addingMask { maskInfo = reviewLabel() }
    needsDisplay = true
  }
  override func mouseUp(with e: NSEvent) {
    if let i = pressedButton {
      pressedButton = nil
      if button(at: e.locationInWindow) == i {
        if CaptureTool.all[i].action == .scroll {
          // Run after AppKit finishes unwinding the current mouseUp event so closing the
          // overlay never triggers focus bounce back to QuanPaste or underlying windows.
          DispatchQueue.main.async { [weak self] in self?.performTool(i) }
        } else {
          performTool(i)
        }
      }
      return
    }
    if lasso != nil {
      finishLasso()
      return
    }
    erasing = false
    if draft?.tool == .polyline { return }
    if initial != nil {
      if selection?.isEmpty != false { selection = hover }
      lockedAnchor = nil
      for p in app.panels where p !== window { p.orderOut(nil) }
    }
    initial = nil
    if selection != nil, performSelectionAction() { return }
    if let gesture = moving, marks != gesture.original {
      let result = marks
      marks = gesture.original
      session.checkpoint()
      marks = result
    }
    moving = nil
    hoverButton(button(at: e.locationInWindow))
    commit()
    needsDisplay = true
  }
  // Keyboard and pointer confirmations must complete the same request. In
  // particular, recognizing a selected region must never save a screenshot.
  func performSelectionAction() -> Bool {
    if recipe != nil { return runRecipe() }
    guard let pending = app.afterSelection, pending == .scroll || pending == .ocr else {
      return false
    }
    if selection == nil { selection = hover }
    if pending == .scroll {
      startScroll()
      return true
    }
    guard let image = crop() else {
      NSSound.beep()
      return true
    }
    app.afterSelection = nil
    if app.interactive?.request.verb == .ocr {
      app.busy = true
      maskInfo = tr("正在识别文字…  Esc 取消", "正在辨識文字…  Esc 取消", "Recognizing text…  Esc cancels")
      needsDisplay = true
      app.ocrTask = Task { @MainActor in
        do { try await app.returnImage(image) } catch {
          if Task.isCancelled { return }
          app.complete(CommandReply(error: error))
        }
        guard !Task.isCancelled else { return }
        app.end()
      }
    } else {
      app.end()
      RecognitionPanel.shared.show(image)
    }
    return true
  }
  func back(_ forward: Bool) {
    if inlineText != nil { commitInlineText() }
    session.back(forward)
    maskInfo = masked ? reviewLabel() : nil
    needsDisplay = true
  }
  override func flagsChanged(with e: NSEvent) {
    guard !app.busy, !picker else { return }
    let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
    if e.keyCode == 56 || e.keyCode == 60 {
      if mods.isEmpty && shiftAlone {
        colorMode.rgb.toggle()
        needsDisplay = true
      }
      // Only a gesture in this editor should suppress an isolated Shift tap.
      shiftAlone =
        mods == .shift && initial == nil && moving == nil && draft == nil && !erasing
    } else {
      shiftAlone = false
    }
  }
  override func keyDown(with e: NSEvent) {
    if e.keyCode == 53 && colorPopover?.isShown == true {
      closeColorPicker()
      return
    }
    if e.keyCode == 53 && inlineText != nil {
      commitInlineText()
      return
    }
    if e.keyCode == 53 && refreshTask != nil {
      stopRefresh()
      return
    }
    if lasso != nil {
      if e.keyCode == 53 {
        lasso = nil
        needsDisplay = true
      }
      return
    }
    if app.ocrTask != nil {
      if e.keyCode == 53 { app.end() }
      return
    }
    if maskTask != nil {
      if e.keyCode == 53 {
        maskTask?.cancel()
        maskTask = nil
        maskInfo = nil
        needsDisplay = true
      }
      return
    }
    shiftAlone = false
    guard !app.busy, maskTask == nil else { return }
    let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
    let sh = mods.contains(.shift)
    let n: CGFloat = sh ? 10 : 1
    if picker, !(123...126).contains(e.keyCode) {
      if e.keyCode == 53 {
        app.end()
      } else if !e.isARepeat {
        if e.keyCode == 8 && mods == .shift {
          copyColor(1)
        } else if e.keyCode == 8 && mods == .control {
          copyColor(2)
        } else if [36, 76].contains(e.keyCode)
          || (e.keyCode == 8 && (mods == .command || mods.isEmpty))
          || LocalBinding.match("editor", e) == "editor.copy"
        {
          copyColor()
        }
      }
      return
    }
    if draft?.tool == .polyline {
      if e.keyCode == 53 {
        draft = nil
        needsDisplay = true
        return
      }
      if [36, 76].contains(e.keyCode) {
        finishPolyline()
        return
      }
    }
    if e.keyCode == 53 && !session.selected.isEmpty {
      session.selected = []
      needsDisplay = true
      return
    }
    if let i = CaptureTool.index(e.keyCode, mods) {
      if CaptureTool.all[i].tool == nil || (barVisible && draft == nil && moving == nil) {
        performTool(i)
      }
      return
    }
    switch Int(e.keyCode) {
    case 96: if !e.isARepeat { refreshScreen(held: true) }
    case 48:
      if reviewMask(backwards: sh) { return }
      guard canvas == nil else { return }
      cycleCandidate(step: sh ? -1 : 1, clearSelection: true)
    case 36, 76: finish(sourcePin == nil ? .copy : .pin)
    case 8:
      if canSample && !e.isARepeat {
        if mods.isEmpty {
          copyColor()
        } else if mods == .shift {
          copyColor(1)
        } else if mods == .control {
          copyColor(2)
        }
      }
    case 51, 117: deleteSelection()
    case 123...126:
      if picker {
        cursor.x = min(
          full.width - 1, max(0, cursor.x + (e.keyCode == 123 ? -n : e.keyCode == 124 ? n : 0)))
        cursor.y = min(
          full.height - 1, max(0, cursor.y + (e.keyCode == 125 ? -n : e.keyCode == 126 ? n : 0)))
        pointerInside = true
        break
      }
      if !session.selected.isEmpty {
        session.nudge(
          dx: e.keyCode == 123 ? -n : e.keyCode == 124 ? n : 0,
          dy: e.keyCode == 125 ? -n : e.keyCode == 126 ? n : 0)
        break
      }
      selection = shift(
        selection ?? hover, e.keyCode == 123 ? -n : e.keyCode == 124 ? n : 0,
        e.keyCode == 125 ? -n : e.keyCode == 126 ? n : 0)
    default: break
    }
    hoverButton(pointerInside ? button(at: CGPoint(x: cursor.x / scale, y: cursor.y / scale)) : nil)
    needsDisplay = true
  }

  func rendered() -> CGImage? { session.rendered() }
  func crop() -> CGImage? { session.crop(selection ?? hover) }

  var sample: CGRect {
    CGRect(
      x: max(0, min(full.width - 1, floor(cursor.x))),
      y: max(0, min(full.height - 1, full.height - 1 - floor(cursor.y))), width: 1, height: 1)
  }
  var canSample: Bool {
    canvas == nil && inlineText == nil && pointerInside && highlighted == nil
      && !styleLayout().contains(where: {
        $0.1.contains(CGPoint(x: cursor.x / scale, y: cursor.y / scale))
      })
      && (initial != nil || (selection?.contains(cursor) ?? true))
  }
  func pixel(_ source: CGImage) -> Int32? {
    guard let img = source.cropping(to: sample),
      let context = RenderPipeline.bitmap(img.width, img.height),
      let bytes = context.data?.assumingMemoryBound(to: UInt8.self)
    else { return nil }
    context.draw(img, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return withExtendedLifetime(context) {
      Int32(bytes[0]) << 16 | Int32(bytes[1]) << 8 | Int32(bytes[2])
    }
  }
  func colorString(_ rgb: Int32, _ format: Int32? = nil) -> String {
    Rules.shared.color(rgb: rgb, mode: format ?? (colorMode.rgb ? 1 : 0))
  }
  func copyColor(_ format: Int32? = nil, to pb: NSPasteboard = actionPasteboard) {
    guard let source = rendered(), let rgb = pixel(source) else { return }
    if picker, let request = app.interactive?.request {
      let code: Int32 = request.format == "rgb" ? 1 : request.format == "hsl" ? 2 : 0
      app.complete(CommandReply(colorString(rgb, code)))
      app.end()
      return
    }
    pb.clearContents()
    guard pb.setString(colorString(rgb, format), forType: .string) else { return }
    if picker {
      app.end()
      return
    }
    copied = true
    needsDisplay = true
    copyTask?.cancel()
    let task = DispatchWorkItem { [weak self] in
      self?.copied = false
      self?.needsDisplay = true
    }
    copyTask = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: task)
  }
  func drawColor(_ source: CGImage, _ c: CGContext) {
    guard canSample, let rgb = pixel(source) else { return }
    let attrs: [NSAttributedString.Key: Any] = [
      .foregroundColor: NSColor.white,
      .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium),
    ]
    let value = colorString(rgb)
    let coord = "\(Int(sample.minX)), \(Int(sample.minY))"
    let showLens = !barVisible && !lensOptions.hidden
    let width: CGFloat = 187
    let height: CGFloat = showLens ? 181 : 70
    let x = cursor.x / scale
    let y = cursor.y / scale
    var rect = CGRect(
      x: max(0, x + width + 18 > bounds.width ? x - width - 18 : x + 18),
      y: max(0, min(bounds.height - height, y - height - 16)), width: width, height: height)
    if barVisible && rect.intersects(bar) {
      rect.origin.y = bar.maxY + height + 6 <= bounds.height ? bar.maxY + 6 : bar.minY - height - 6
    }
    NSColor(white: 0.08, alpha: 0.96).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
    if showLens {
      let lens = CGRect(x: rect.minX + 6, y: rect.minY + 70, width: 175, height: 105)
      let zoom = lensOptions.zoom
      let area = lensOptions.sampleArea(sample)
      let clipped = area.intersection(full)
      let start = CGPoint(
        x: lens.midX - area.width * zoom / 2, y: lens.midY - area.height * zoom / 2)
      c.saveGState()
      c.clip(to: lens)
      c.interpolationQuality = .none
      if let part = source.cropping(to: clipped) {
        c.draw(
          part,
          in: CGRect(
            x: start.x + (clipped.minX - area.minX) * zoom,
            y: start.y + (area.maxY - clipped.maxY) * zoom, width: clipped.width * zoom,
            height: clipped.height * zoom))
      }
      if lensOptions.grid {
        c.setStrokeColor(NSColor.black.withAlphaComponent(0.28).cgColor)
        c.setLineWidth(0.5)
        for x in 0...Int(area.width) {
          let v = start.x + CGFloat(x) * zoom
          c.move(to: CGPoint(x: v, y: lens.minY))
          c.addLine(to: CGPoint(x: v, y: lens.maxY))
        }
        for y in 0...Int(area.height) {
          let v = start.y + CGFloat(y) * zoom
          c.move(to: CGPoint(x: lens.minX, y: v))
          c.addLine(to: CGPoint(x: lens.maxX, y: v))
        }
        c.strokePath()
      }
      c.restoreGState()
      c.setStrokeColor(NSColor.systemRed.cgColor)
      c.stroke(CGRect(x: lens.midX - zoom / 2, y: lens.midY - zoom / 2, width: zoom, height: zoom))
    }
    let swatch = CGRect(x: rect.minX + 10, y: rect.minY + 29, width: 14, height: 14)
    NSColor(
      srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: 1
    ).setFill()
    swatch.fill()
    NSColor.white.setStroke()
    NSBezierPath(rect: swatch).stroke()
    (copied ? tr("已复制", "已複製", "Copied") : coord).draw(
      at: CGPoint(x: rect.minX + 10, y: rect.minY + 47), withAttributes: attrs)
    value.draw(at: CGPoint(x: rect.minX + 30, y: rect.minY + 28), withAttributes: attrs)
    let hint =
      picker
      ? tr("C 复制 HEX    Shift+C 复制 RGB", "C 複製 HEX    Shift+C 複製 RGB", "C Copy HEX    Shift+C Copy RGB")
      : tr("C 复制颜色    Shift 切换格式", "C 複製顏色    Shift 切換格式", "C Copy    Shift HEX / RGB")
    let style: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 11, weight: .medium),
      .foregroundColor: NSColor(white: 0.85, alpha: 1),
    ]
    NSColor.white.withAlphaComponent(0.2).setFill()
    CGRect(x: rect.minX + 9, y: rect.minY + 23, width: width - 18, height: 1).fill()
    hint.draw(
      at: CGPoint(x: rect.midX - hint.size(withAttributes: style).width / 2, y: rect.minY + 5),
      withAttributes: style)
  }
  override func draw(_ dirty: NSRect) {
    let c = NSGraphicsContext.current!.cgContext
    let visible = canvas?.visiblePixels ?? full
    guard let source = session.preview(visible) else {
      NSColor.black.setFill()
      bounds.fill()
      tr("无法渲染，请缩小图片或退出。", "無法算繪，請縮小圖片或結束。", "Unable to render. Reduce image size or exit.").draw(
        at: bounds.center, withAttributes: [.foregroundColor: NSColor.white])
      if barVisible { drawToolbar() }
      return
    }
    if board == .clear {
      NSColor.darkGray.setFill()
      bounds.fill()
    }
    if let canvas {
      NSColor(white: 0.11, alpha: 1).setFill()
      bounds.fill()
      c.saveGState()
      c.clip(to: canvas.viewport)
      if board == .clear {
        NSColor.darkGray.setFill()
        drawingRect.fill()
      }
    }
    let frame = visible.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale)).offsetBy(
      dx: offset.x, dy: offset.y)
    c.draw(source, in: frame)
    let attrs: [NSAttributedString.Key: Any] = [
      .foregroundColor: NSColor.white,
      .font: NSFont.monospacedSystemFont(ofSize: 14, weight: .medium),
    ]
    let r = selection ?? hover
    let box = r.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale)).offsetBy(
      dx: offset.x, dy: offset.y)
    if !picker {
      c.addRect(bounds)
      c.addRect(box)
      c.setFillColor(NSColor.black.withAlphaComponent(0.47).cgColor)
      c.fillPath(using: .evenOdd)
      c.setStrokeColor(NSColor.systemTeal.cgColor)
      c.stroke(box, width: selection == nil ? 1.5 : 1)
      if canvas == nil {
        if selection != nil {
          for x in [box.minX, box.midX, box.maxX] {
            for y in [box.minY, box.midY, box.maxY] where x != box.midX || y != box.midY {
              NSColor.white.setFill()
              CGRect(x: x - 2, y: y - 2, width: 4, height: 4).fill()
            }
          }
        }
        drawDimensionBadge(for: r, box: box, attrs: attrs)
      }
    }
    drawHandles(c)
    drawLasso(c)
    if let canvas {
      c.restoreGState()
      if !picker {
        // Draw crisp unclipped crop handles along the visible portion of the selection border
        // so tall scrolling screenshots always show grabbable side/top/bottom handles.
        let vis = box.intersection(canvas.viewport)
        if !vis.isEmpty {
          let midY = vis.midY
          let midX = vis.midX
          var handles = [CGPoint]()
          if box.minX >= canvas.viewport.minX - 1 && box.minX <= canvas.viewport.maxX + 1 {
            handles.append(CGPoint(x: box.minX, y: midY))
          }
          if box.maxX >= canvas.viewport.minX - 1 && box.maxX <= canvas.viewport.maxX + 1 {
            handles.append(CGPoint(x: box.maxX, y: midY))
          }
          if box.maxY >= canvas.viewport.minY - 1 && box.maxY <= canvas.viewport.maxY + 1 {
            handles.append(CGPoint(x: midX, y: box.maxY))
            handles.append(CGPoint(x: box.minX, y: box.maxY))
            handles.append(CGPoint(x: box.maxX, y: box.maxY))
          }
          if box.minY >= canvas.viewport.minY - 1 && box.minY <= canvas.viewport.maxY + 1 {
            handles.append(CGPoint(x: midX, y: box.minY))
            handles.append(CGPoint(x: box.minX, y: box.minY))
            handles.append(CGPoint(x: box.maxX, y: box.minY))
          }
          for h in handles {
            let dot = CGRect(x: h.x - 3, y: h.y - 3, width: 6, height: 6)
            NSColor.white.setFill()
            dot.fill()
            NSColor.systemTeal.setStroke()
            c.stroke(dot, width: 1)
          }
        }
      }
      drawHeader(canvas, region: r)
    }
    drawColor(source, c)
    drawMaskInfo()
    if barVisible {
      drawStyles()
      drawToolbar()
      drawSizeHint()
    }
  }

  private func drawDimensionBadge(
    for r: CGRect, box: CGRect, attrs: [NSAttributedString.Key: Any]
  ) {
    let sizeText = dimensions(r)
    let sizeWidth = ceil(sizeText.size(withAttributes: attrs).width)
    let height: CGFloat = 26
    let paddingX: CGFloat = 8

    var tagText: String?
    var hintText: String?
    if selection == nil {
      tagText = hoverChoice.kind.label
      if detectedChoices.count > 1 {
        hintText =
          "\(candidate + 1)/\(detectedChoices.count) " + tr("滚轮/Tab", "滾輪/Tab", "Scroll/Tab")
      }
    }

    let tagAttrs: [NSAttributedString.Key: Any] = [
      .foregroundColor: NSColor.systemTeal.blended(withFraction: 0.35, of: .white)
        ?? NSColor.systemTeal,
      .font: NSFont.systemFont(ofSize: 12, weight: .medium),
    ]
    let hintAttrs: [NSAttributedString.Key: Any] = [
      .foregroundColor: NSColor(white: 0.78, alpha: 1),
      .font: NSFont.systemFont(ofSize: 11, weight: .regular),
    ]

    var totalWidth = paddingX * 2 + sizeWidth
    if let tagText {
      totalWidth += 8 + ceil(tagText.size(withAttributes: tagAttrs).width)
    }
    if let hintText {
      totalWidth += 8 + ceil(hintText.size(withAttributes: hintAttrs).width)
    }
    totalWidth = max(116, min(bounds.width - 8, totalWidth))

    let fitsAbove = box.maxY + 4 + height <= bounds.height
    let pillY =
      fitsAbove ? box.maxY + 4 : max(4, min(bounds.height - height - 4, box.maxY - height - 6))
    let rawX = fitsAbove ? box.minX : (box.minX + 6)
    let pillX = min(bounds.width - totalWidth - 4, max(4, rawX))
    let pill = CGRect(x: pillX, y: pillY, width: totalWidth, height: height)

    let path = NSBezierPath(roundedRect: pill, xRadius: 6, yRadius: 6)
    NSColor(white: 0.08, alpha: 0.88).setFill()
    path.fill()
    NSColor.white.withAlphaComponent(0.14).setStroke()
    path.lineWidth = 0.5
    path.stroke()

    var drawX = pill.minX + paddingX
    sizeText.draw(at: CGPoint(x: drawX, y: pill.minY + 4), withAttributes: attrs)
    drawX += sizeWidth
    if let tagText {
      drawX += 8
      tagText.draw(at: CGPoint(x: drawX, y: pill.minY + 5), withAttributes: tagAttrs)
      drawX += ceil(tagText.size(withAttributes: tagAttrs).width)
    }
    if let hintText {
      drawX += 8
      hintText.draw(at: CGPoint(x: drawX, y: pill.minY + 6), withAttributes: hintAttrs)
    }
  }
}

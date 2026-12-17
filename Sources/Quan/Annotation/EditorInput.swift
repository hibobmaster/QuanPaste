import AppKit

extension Editor {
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
      x: Rules.coordinate(position: windowPoint.x - offset.x, scale: scale, bound: full.width),
      y: Rules.coordinate(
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
  func handleMouseExited(with e: NSEvent) {
    pointerInside = false
    shiftAlone = false
    clearSizeHint()
    hoverButton(nil)
    needsDisplay = true
  }
  func handleMouseMoved(with e: NSEvent) {
    pointerInside = true
    hoverButton(button(at: e.locationInWindow))
    cursor = point(e)
    if draft?.tool == .polyline, let n = draft?.points.count, n > 1 {
      draft?.points[n - 1] = cursor
    }
    if selection == nil && canvas == nil {
      if let anchor = lockedAnchor,
        cursor.distance(anchor) <= 14 * scale,
        hover.insetBy(dx: -6 * scale, dy: -6 * scale).contains(cursor)
      {
        // Preserve the user's Tab/scroll-wheel candidate through natural hand micro-jitter.
      } else if preferredScope == .screen, let anchor = lockedAnchor,
        cursor.distance(anchor) <= 36 * scale
      {
        // Keep explicit full-screen Tab selection stable across modest pointer motion.
      } else {
        detect(preserveScope: preferredScope != .auto && preferredScope != .screen)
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
  func handleMouseDown(with e: NSEvent) {
    guard !environment.agent.busy, maskTask == nil else { return }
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
  func handleScrollWheel(with e: NSEvent) {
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
  func handleMouseDragged(with e: NSEvent) {
    if pressedButton != nil {
      hoverButton(button(at: e.locationInWindow))
      return
    }
    guard !environment.agent.busy, maskTask == nil else { return }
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
  func handleMouseUp(with e: NSEvent) {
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
      preferredScope = .auto
      preferredWindowID = nil
      preferredAreaRatio = nil
      lockedBehindRect = nil
      for p in environment.agent.panels where p !== window { p.orderOut(nil) }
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
    let agent = environment.agent
    guard let pending = agent.afterSelection, pending == .scroll || pending == .ocr else {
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
    agent.afterSelection = nil
    if agent.interactive?.request.verb == .ocr {
      agent.busy = true
      maskInfo = tr("editor.recognizing_text_esc_cancels")
      needsDisplay = true
      agent.ocrTask = Task { @MainActor in
        do { try await agent.returnImage(image) } catch {
          if Task.isCancelled { return }
          agent.complete(CommandReply(error: error))
        }
        guard !Task.isCancelled else { return }
        agent.end()
      }
    } else {
      agent.end()
      RecognitionPanel.shared.show(image, pasteboard: environment.pasteboard)
    }
    return true
  }
  package func back(_ forward: Bool) {
    if inlineText != nil { commitInlineText() }
    session.back(forward)
    maskInfo = masked ? reviewLabel() : nil
    needsDisplay = true
  }
  func handleFlagsChanged(with e: NSEvent) {
    guard !environment.agent.busy, !picker else { return }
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
  func handleKeyDown(with e: NSEvent) {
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
    if environment.agent.ocrTask != nil {
      if e.keyCode == 53 { environment.agent.end() }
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
    guard !environment.agent.busy, maskTask == nil else { return }
    let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
    let sh = mods.contains(.shift)
    let n: CGFloat = sh ? 10 : 1
    if picker, !(123...126).contains(e.keyCode) {
      if e.keyCode == 53 {
        environment.agent.end()
      } else if !e.isARepeat {
        if e.keyCode == 8 && mods == .shift {
          copyColor(1, to: environment.pasteboard)
        } else if e.keyCode == 8 && mods == .control {
          copyColor(2, to: environment.pasteboard)
        } else if [36, 76].contains(e.keyCode)
          || (e.keyCode == 8 && (mods == .command || mods.isEmpty))
          || LocalBinding.match("editor", e, prefs: environment.preferences) == "editor.copy"
        {
          copyColor(to: environment.pasteboard)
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
          copyColor(to: environment.pasteboard)
        } else if mods == .shift {
          copyColor(1, to: environment.pasteboard)
        } else if mods == .control {
          copyColor(2, to: environment.pasteboard)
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

}

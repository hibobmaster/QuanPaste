import AppKit
import OSLog
import ScreenCaptureKit

extension ScrollController {
  private func logFocusDiagnostic(_ reason: String) {
    let front = NSWorkspace.shared.frontmostApplication
    let frontPid = front?.processIdentifier ?? -1
    let frontName = front?.localizedName ?? "nil"
    let windows = ScrollTarget.ordered()
    let atPt = ScrollTarget.at(point, in: windows)
    let targetPid = target?.pid ?? -1
    let targetWin = target?.window ?? 0
    let axFrame = target.flatMap { AXUIElement.focusedFrame(for: $0.pid) }
    let activeWin = target.flatMap {
      ScrollTarget.activeWindow(for: $0.pid, windows: windows) { axFrame }
    }
    let top = NSScreen.screens.first?.frame.maxY ?? 0
    let hit = NSWindow.windowNumber(
      at: CGPoint(x: point.x, y: top - point.y), belowWindowWithWindowNumber: 0)
    Log.scroll.notice(
      "\(reason, privacy: .public): nsAppActive=\(NSApp.isActive) front=\(frontName, privacy: .public)(\(frontPid)) targetPid=\(targetPid) targetWin=\(targetWin) atPtWin=\(atPt?.window ?? 0) activeWin=\(activeWin?.window ?? 0) hitWin=\(hit) targetBounds=\(String(describing: self.target?.bounds), privacy: .public) axFrame=\(String(describing: axFrame), privacy: .public) rect=\(String(describing: self.rect), privacy: .public) pt=\(String(describing: self.point), privacy: .public)"
    )
  }

  private func activateTargetIfRequested() async {
    guard shouldActivateTarget else { return }
    shouldActivateTarget = false
    guard let target, driver.accessState() == .granted else { return }
    if NSApp.isActive || !driver.available(target, point) {
      if let running = NSRunningApplication(processIdentifier: target.pid) {
        if NSApp.isActive {
          NSApp.yieldActivation(to: running)
        }
        running.activate()
      }
      for _ in 0..<10 {
        try? await Task.sleep(for: .milliseconds(50))
        if Task.isCancelled { return }
        if !NSApp.isActive && driver.available(target, point) { break }
      }
    }
    let canAuto = driver.available(target, point)
    if !canAuto { logFocusDiagnostic("activateTargetIfRequested_failed") }
    automatic = canAuto
    run.automatic = canAuto
  }

  private func isSameAppUnobstructed(_ target: ScrollTarget) -> Bool {
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid,
      ScrollTarget.at(point) == target,
      let top = NSScreen.screens.first?.frame.maxY
    else { return false }
    let hit = NSWindow.windowNumber(
      at: CGPoint(x: point.x, y: top - point.y), belowWindowWithWindowNumber: 0)
    return hit == Int(target.window)
  }

  /// Checks whether the target window is still focused. If the target app is still frontmost
  /// and unobstructed at `point`, tolerates a brief transient browser AX/tooltip hiccup by
  /// re-checking once after 140ms before reporting lost focus.
  private func isTargetAvailable() async throws -> Bool {
    guard let target else { return false }
    if driver.available(target, point) { return true }
    guard isSameAppUnobstructed(target) else {
      logFocusDiagnostic("lostFocus_immediate")
      return false
    }
    try await Task.sleep(for: .milliseconds(140))
    try Task.checkCancellation()
    let ok = driver.available(target, point)
    if !ok { logFocusDiagnostic("lostFocus_after_retry") }
    return ok
  }

  private func sendStep(_ step: Int32) async throws -> Bool {
    if driver.send(target, to: point, distance: step) { return true }
    guard let target, isSameAppUnobstructed(target) else {
      logFocusDiagnostic("sendStep_failed_immediate")
      return false
    }
    try await Task.sleep(for: .milliseconds(140))
    try Task.checkCancellation()
    let ok = driver.send(target, to: point, distance: step)
    if !ok { logFocusDiagnostic("sendStep_failed_after_retry") }
    return ok
  }

  package func start(initialHint: String? = nil) {
    task?.cancel()
    paused = false
    warning = false
    updateBorderColor()
    hint = automatic ? tr("scroll.preparing_to_scroll") : (initialHint ?? manualHint)
    run = ScrollRun(automatic: automatic, accepted: max(0, frameCount - 1))
    task = Task { @MainActor in
      do {
        await activateTargetIfRequested()
        try Task.checkCancellation()
        updateBorderColor()
        hint = automatic ? tr("scroll.preparing_to_scroll") : (initialHint ?? manualHint)
        let content = try await SCShareableContent.excludingDesktopWindows(
          false, onScreenWindowsOnly: true)
        if !ready {
          let first = try await snapshot(content)
          try Task.checkCancellation()
          guard await assembler.start(first) else { throw CocoaError(.fileReadTooLarge) }
          await update()
          ready = true
        }
        var settleRetries = 0
        var recoveredThisStep = false
        while !Task.isCancelled {
          if automatic {
            let step = stepPlanner.current
            guard try await sendStep(step) else {
              automatic = false
              run.automatic = false
              updateBorderColor()
              hint =
                driver.accessState() == .granted
                ? tr("scroll.focus_the_target_and")
                : tr("scroll.permission_required_switched_to", PrivacyPane.accessibility.section)
              continue
            }
            hint = tr("scroll.scrolling_down")
            try await Task.sleep(for: .milliseconds(220))
            let frame = try await settledFrame(content)
            try Task.checkCancellation()
            if !(try await isTargetAvailable()) {
              automatic = false
              pause(tr("scroll.target_lost_focus_refocus"))
              return
            }
            let expectedPixels = Int((CGFloat(step) * scale).rounded())
            var outcome = await assembler.append(frame, hintShift: expectedPixels)
            try Task.checkCancellation()

            // Retry once if the page was still mid-transition (e.g. smooth scroll / lazy load).
            if outcome == .uncertain, settleRetries < 1 {
              settleRetries += 1
              try await Task.sleep(for: .milliseconds(180))
              let retryFrame = try await settledFrame(content)
              try Task.checkCancellation()
              if !(try await isTargetAvailable()) {
                automatic = false
                pause(tr("scroll.target_lost_focus_refocus"))
                return
              }
              outcome = await assembler.append(retryFrame, hintShift: expectedPixels)
              try Task.checkCancellation()
            }

            // If still uncertain, attempt automatic overshoot recovery by backing up half a step
            // and halving future step sizes.
            if outcome == .uncertain, !recoveredThisStep,
              let reverseStep = stepPlanner.backoffForOvershoot(),
              driver.sendReverse(target, to: point, distance: reverseStep)
            {
              recoveredThisStep = true
              settleRetries = 0
              hint = tr("scroll.step_too_large_auto")
              try await Task.sleep(for: .milliseconds(240))
              let recoveredFrame = try await settledFrame(content)
              try Task.checkCancellation()
              if !(try await isTargetAvailable()) {
                automatic = false
                pause(tr("scroll.target_lost_focus_refocus"))
                return
              }
              outcome = await assembler.append(
                recoveredFrame, hintShift: Int((CGFloat(stepPlanner.current) * scale).rounded()))
              try Task.checkCancellation()
              if outcome == .duplicate || outcome == .backward {
                continue
              }
            }

            if case .accepted(let shift) = outcome {
              settleRetries = 0
              recoveredThisStep = false
              let span = await assembler.scrollableSpan() ?? Int(rect.height)
              stepPlanner.record(
                shiftPoints: CGFloat(shift) / scale,
                scrollablePoints: CGFloat(span) / scale)
            } else {
              settleRetries = 0
              recoveredThisStep = false
            }

            switch run.consume(outcome) {
            case .preview:
              warning = false
              updateBorderColor()
              await update()
            case .wait: break
            case .manual:
              automatic = false
              hint = tr("scroll.no_movement_scroll_manually")
            case .pause:
              Log.scroll.notice(
                "auto_pause_no_overlap step=\(step) accepted=\(self.run.accepted) rect=\(String(describing: self.rect), privacy: .public)"
              )
              automatic = false
              pause(tr("scroll.no_overlap_scroll_back"))
              return
            case .limit:
              finish(limit: true)
              return
            case .finish:
              finish()
              return
            }
          } else {
            // Fluid manual mode: sample continuously without blocking on trackpad inertia,
            // ignore upward bounce, and auto-reconnect if user scrolls too fast and backs up.
            try await Task.sleep(for: .milliseconds(95))
            let frame = try await snapshot(content)
            try Task.checkCancellation()
            let outcome = await assembler.append(frame)
            try Task.checkCancellation()
            switch outcome {
            case .accepted(let shift):
              _ = run.consume(.accepted(shift))
              warning = false
              updateBorderColor()
              hint = manualHint
              await update()
            case .duplicate:
              _ = run.consume(.duplicate)
            case .backward:
              _ = run.consume(.backward)
              if !warning {
                hint = tr("scroll.scrolled_up_continue_scrolling")
              }
            case .uncertain:
              warning = true
              updateBorderColor()
              hint = tr("scroll.no_overlap_scroll_back_2")
            case .limit:
              finish(limit: true)
              return
            }
          }
        }
      } catch is CancellationError {} catch {
        guard !Task.isCancelled else { return }
        Log.scroll.error("scroll_loop_error: \(error.localizedDescription, privacy: .public)")
        logFocusDiagnostic("scroll_loop_error")
        pause(tr("scroll.restore_the_target_window"))
      }
    }
  }

  /// Waits for vertical scroll motion to settle. Tolerates localized animations (GIFs,
  /// spinners, fading overlay scrollbars) and always returns the latest frame rather than
  /// aborting automatic scrolling prematurely.
  func settledFrame(_ content: SCShareableContent) async throws -> CGImage {
    var previous = try await snapshot(content)
    for _ in 0..<7 {
      try await Task.sleep(for: .milliseconds(70))
      let frame = try await snapshot(content)
      try Task.checkCancellation()
      let settled = await Task.detached(priority: .userInitiated) { [previous] in
        guard let a = ScanLines(previous), let b = ScanLines(frame) else { return false }
        return a.isSettled(b)
      }.value
      try Task.checkCancellation()
      if settled { return frame }
      previous = frame
    }
    return previous
  }

  func update() async {
    let (thumb, h, n, undo) = await assembler.preview()
    let depth = await assembler.undoCount()
    let grew = n > frameCount && frameCount > 0
    preview = thumb.map { NSImage(cgImage: $0, size: .zero) }
    stitchedHeight = h
    frames = n
    info = "\(Int(rect.width)) × \(h) · \(n)"
    frameCount = n
    canUndo = undo
    undoCount = depth
    if grew { border?.pulse() }
  }

  func pause(_ message: String) {
    task?.cancel()
    paused = true
    warning = false
    updateBorderColor()
    hint = message
  }

  package func undo() {
    pause(tr("scroll.paused_scroll_back_before"))
    task = Task {
      await assembler.undo()
      await update()
    }
  }

  package func close(preserveRequest: Bool = false) {
    let agent = environment.agent
    if !preserveRequest { agent.complete(CommandReply(error: CommandFailure.cancelled)) }
    inputMonitor.stop()
    shortcutsActive = false
    task?.cancel()
    task = nil
    border?.close()
    border = nil
    panel?.orderOut(nil)
    panel?.contentView = nil
    panel = nil
    agent.scrolling = nil
    agent.busy = false
  }

  package func finish(limit: Bool = false, quickCopy: Bool = false) {
    let env = environment
    let agent = env.agent
    let prefs = env.preferences
    let store = env.store
    task?.cancel()
    ready = false
    task = Task {
      let (result, contentSelection) = await assembler.resultWithSelection()
      guard !Task.isCancelled else { return }
      let captureScale = scale
      let targetDisplay = display
      close(preserveRequest: true)
      guard let result else {
        agent.complete(CommandReply(error: CommandFailure.failed))
        alert(tr("scroll.stitching_failed"))
        return
      }
      if limit {
        alert(tr("scroll.size_limit_reached_keeping"))
      }
      if quickCopy {
        let cropped: CGImage
        if let sel = contentSelection,
          let cut = result.cropping(
            to: CGRect(
              x: sel.minX, y: CGFloat(result.height) - sel.maxY, width: sel.width,
              height: sel.height))
        {
          cropped = cut
        } else {
          cropped = result
        }
        let style = FrameStyle(prefs)
        let finalImg = style.render(cropped) ?? cropped
        let logicalSize = NSSize(
          width: CGFloat(finalImg.width) / captureScale,
          height: CGFloat(finalImg.height) / captureScale)
        if agent.interactive != nil {
          try? await agent.returnImage(finalImg)
          return
        }
        do {
          try await ImageTransfer.copy(
            finalImg, size: logicalSize, withFile: prefs.bool(forKey: "copyWithFile"),
            preferences: prefs, directory: env.transfersDirectory, to: env.pasteboard)
          let historyLimit = prefs.bool(forKey: "history") ? prefs.integer(forKey: "limit") : 0
          if historyLimit > 0 {
            try? await store.add(
              finalImg, limit: historyLimit, id: UUID().uuidString.lowercased(), snapshot: nil)
            NotificationCenter.default.post(name: .shotsChanged, object: nil)
          }
          if prefs.bool(forKey: "autoExport") {
            var config = Export(environment: env).fitting(finalImg)
            var canAutoExport = true
            #if QUAN_SANDBOX
              canAutoExport = await MainActor.run {
                config.authorizeIfNeeded(preferences: prefs)
              }
            #endif
            if canAutoExport {
              _ = try? await store.quickSave(finalImg, config)
            }
          }
        } catch {
          alert(error.localizedDescription)
        }
        return
      }
      agent.edit(
        ImageDocument(source: result, scale: captureScale, selection: contentSelection),
        on: targetDisplay)
    }
  }
}

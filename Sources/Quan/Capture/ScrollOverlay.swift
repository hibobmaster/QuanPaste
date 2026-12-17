import AppKit

final class NonKeyPanel: Panel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

/// Active-session keyboard & manual-scroll monitor that works without stealing focus
/// from the target window: swallows Esc / Return / Space / Cmd+Z cleanly and detects
/// real user trackpad/wheel scrolling to hand over smoothly from Auto to Manual mode.
@MainActor final class ScrollInputMonitor {
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var globalFallback: Any?
  private var localFallback: Any?
  private weak var owner: ScrollController?
  var interceptsKeys: Bool { tap != nil || globalFallback != nil }

  func start(for controller: ScrollController) {
    stop()
    owner = controller
    if PrivacyPane.canInterceptEvents(preferences: controller.environment.preferences) {
      let mask =
        (CGEventMask(1) << CGEventType.keyDown.rawValue)
        | (CGEventMask(1) << CGEventType.scrollWheel.rawValue)
      let unmanaged = Unmanaged.passUnretained(self).toOpaque()
      if let port = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask,
        callback: { _, type, event, userInfo in
          guard let userInfo else { return Unmanaged.passUnretained(event) }
          let tag = event.getIntegerValueField(.eventSourceUserData)
          let dy = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
          let lines = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
          let location = event.location
          let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
          let flags = event.flags
          let monitor = Unmanaged<ScrollInputMonitor>.fromOpaque(userInfo).takeUnretainedValue()
          let consumed = MainActor.assumeIsolated {
            monitor.handleTap(
              type: type, tag: tag, dy: dy, lines: lines, location: location, keyCode: keyCode,
              flags: flags)
          }
          return consumed ? nil : Unmanaged.passUnretained(event)
        }, userInfo: unmanaged),
        let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
      {
        tap = port
        source = runLoopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return
      }
    }
    // Fallback when Accessibility is unavailable (manual mode only): observe global/local keys.
    #if !QUAN_SANDBOX
      globalFallback = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
        let keyCode = Int64(event.keyCode)
        let flags = event.modifierFlags
        Task { @MainActor in _ = self?.handleKey(keyCode: keyCode, flags: flags) }
      }
    #endif
    localFallback = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      let consumed = MainActor.assumeIsolated {
        self?.handleKey(keyCode: Int64(event.keyCode), flags: event.modifierFlags) ?? false
      }
      return consumed ? nil : event
    }
  }

  func refreshForPermissionIfNeeded(for controller: ScrollController) {
    guard tap == nil,
      PrivacyPane.canInterceptEvents(preferences: controller.environment.preferences)
    else { return }
    start(for: controller)
  }

  func stop() {
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    source = nil
    if let tap { CFMachPortInvalidate(tap) }
    tap = nil
    if let globalFallback { NSEvent.removeMonitor(globalFallback) }
    globalFallback = nil
    if let localFallback { NSEvent.removeMonitor(localFallback) }
    localFallback = nil
    owner = nil
  }

  private func handleTap(
    type: CGEventType, tag: Int64, dy: Int64, lines: Int64, location: CGPoint, keyCode: Int64,
    flags: CGEventFlags
  ) -> Bool {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
      return false
    }
    if type == .scrollWheel {
      if tag != ScrollTarget.syntheticWheelTag, dy != 0 || lines != 0,
        owner?.containsQuartzPoint(location) == true
      {
        owner?.handoverToManual()
      }
      return false
    }
    if type == .keyDown {
      var mods: NSEvent.ModifierFlags = []
      if flags.contains(.maskCommand) { mods.insert(.command) }
      if flags.contains(.maskControl) { mods.insert(.control) }
      if flags.contains(.maskAlternate) { mods.insert(.option) }
      if flags.contains(.maskShift) { mods.insert(.shift) }
      return handleKey(keyCode: keyCode, flags: mods)
    }
    return false
  }

  private func handleKey(keyCode: Int64, flags: NSEvent.ModifierFlags) -> Bool {
    guard let owner else { return false }
    let mods = flags.intersection([.command, .control, .option, .shift])
    if mods.isEmpty {
      switch keyCode {
      case 53:  // Esc
        owner.close()
        return true
      case 36, 76:  // Return / Numpad Enter
        if owner.ready { owner.finish() }
        return true
      case 49:  // Space
        owner.togglePause()
        return true
      default:
        return false
      }
    }
    if mods == .command && keyCode == 6 {  // Cmd+Z
      if owner.canUndo { owner.undo() }
      return true
    }
    return false
  }
}

/// Click-through 4-edge visual frame drawn strictly outside the selected capture region,
/// so the user always sees the active scroll area while WindowServer hit-testing inside
/// the region remains completely unobstructed.
@MainActor final class ScrollRegionBorder {
  private var edges = [Panel]()
  private var color: NSColor = .systemBlue
  private var pulseTask: Task<Void, Never>?

  init(display: NSScreen, rect: CGRect, scale: CGFloat) {
    let screenRect = CGRect(
      x: display.frame.minX + rect.minX / scale,
      y: display.frame.minY + rect.minY / scale,
      width: rect.width / scale,
      height: rect.height / scale)
    let t: CGFloat = 2
    let gap: CGFloat = 1
    let frames = [
      CGRect(
        x: screenRect.minX - gap - t, y: screenRect.maxY + gap,
        width: screenRect.width + 2 * (gap + t), height: t),
      CGRect(
        x: screenRect.minX - gap - t, y: screenRect.minY - gap - t,
        width: screenRect.width + 2 * (gap + t), height: t),
      CGRect(
        x: screenRect.minX - gap - t, y: screenRect.minY - gap,
        width: t, height: screenRect.height + 2 * gap),
      CGRect(
        x: screenRect.maxX + gap, y: screenRect.minY - gap,
        width: t, height: screenRect.height + 2 * gap),
    ]
    for raw in frames {
      let clipped = raw.intersection(display.frame)
      guard !clipped.isEmpty, clipped.width >= 1, clipped.height >= 1 else { continue }
      let p = NonKeyPanel(clipped)
      p.level = .screenSaver
      p.ignoresMouseEvents = true
      p.animationBehavior = .none
      p.hasShadow = false
      p.isOpaque = false
      p.backgroundColor = color.withAlphaComponent(0.82)
      p.orderFrontRegardless()
      edges.append(p)
    }
  }

  func setColor(_ newColor: NSColor) {
    guard newColor != color else { return }
    color = newColor
    for edge in edges { edge.backgroundColor = newColor.withAlphaComponent(0.82) }
  }

  func pulse() {
    pulseTask?.cancel()
    for edge in edges { edge.backgroundColor = color.withAlphaComponent(1.0) }
    pulseTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .milliseconds(160))
      guard let self, !Task.isCancelled else { return }
      for edge in self.edges { edge.backgroundColor = self.color.withAlphaComponent(0.82) }
    }
  }

  func setVisible(_ visible: Bool) {
    for edge in edges {
      if visible {
        edge.orderFrontRegardless()
      } else {
        edge.orderOut(nil)
      }
    }
  }

  func close() {
    pulseTask?.cancel()
    pulseTask = nil
    for edge in edges { edge.orderOut(nil) }
    edges.removeAll()
  }
}

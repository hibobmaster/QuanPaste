#if QUAN_SANDBOX_TEST
  import AppKit
  import Carbon

  @MainActor package enum SandboxWorkflow {
    static func report(_ message: String) {
      FileHandle.standardOutput.write(Data((message + "\n").utf8))
    }

    static func probeInput(request: Bool) {
      report("PostEvent before=\(CGPreflightPostEventAccess())")
      if request && !CGPreflightPostEventAccess() {
        report("PostEvent request=\(CGRequestPostEventAccess())")
      }
      report("PostEvent preflight=\(CGPreflightPostEventAccess())")
      let env = AppEnvironment.ephemeral()
      defer { env.cleanup() }
      env.preferences.set(true, forKey: "superCapture")
      var selection: CaptureDrag?
      let gesture = SuperCapture(environment: env) { selection = $0 }
      gesture.install()
      report("Gesture tap installed=\(gesture.installed)")
      if gesture.installed {
        let flags: CGEventFlags = [.maskAlternate, .maskShift]
        let start = CGPoint(x: 100, y: 100)
        let end = CGPoint(x: 300, y: 240)
        if !gesture.handle(.leftMouseDown, flags: [], location: start),
          gesture.handle(.leftMouseDown, flags: flags, location: start),
          gesture.handle(.leftMouseDragged, flags: flags, location: end),
          gesture.handle(.leftMouseUp, flags: [], location: end),
          let selection, selection.finished, selection.started,
          let image = RenderPipeline.bitmap(Int(selection.frame.width), Int(selection.frame.height))?.makeImage()
        {
          let editor = Editor(image, selection.frame, false, environment: env)
          selection.present(in: editor)
          if let rect = editor.selection, rect.width == 200 * editor.scale, rect.height == 140 * editor.scale {
            report("PASS gesture handling and editor selection")
          } else {
            report("FAIL gesture selection bounds")
          }
        } else {
          report("FAIL gesture input handling")
        }
      }
      env.preferences.set(false, forKey: "superCapture")
      gesture.install()
    }

    static func requireBookmark(_ prefs: UserDefaults) throws -> Data {
      guard let data = prefs.data(forKey: "exportFolderBookmark") else { throw CocoaError(.fileReadCorruptFile) }
      return data
    }

    package static func folder(pick: Bool) throws {
      NSApplication.shared.finishLaunching()
      let env = AppEnvironment.ephemeral()
      defer { env.cleanup() }
      let prefs = env.preferences
      let cache = AppEnvironment.live().dataRoot.appendingPathComponent("sandbox-folder-test.plist")
      if pick {
        let panel = NSOpenPanel()
        panel.title = "QuanPaste Sandbox Export Test"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url,
          url.lastPathComponent.hasPrefix("QP-Export-")
        else { throw CocoaError(.userCancelled) }
        try Export.rememberFolder(url, preferences: prefs)
        prefs.set(url.path, forKey: "path")
        let values: [String: Any] = ["path": url.path, "exportFolderBookmark": try requireBookmark(prefs)]
        try FileManager.default.createDirectory(
          at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).write(
          to: cache, options: .atomic)
      } else {
        let data = try Data(contentsOf: cache)
        let values = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        guard let values, values["exportFolderBookmark"] is Data else { throw CocoaError(.fileReadCorruptFile) }
        for (key, value) in values { prefs.set(value, forKey: key) }
        try Export.refreshFolder(prefs)
      }
      guard let image = RenderPipeline.bitmap(128, 64)?.makeImage() else { throw CocoaError(.fileReadUnknown) }
      let config = Export(environment: env, format: "PNG")
      let file = try Codec.save(image, config)
      try config.withDirectory { dir in
        guard dir.path == config.directory.path, dir.path == file.deletingLastPathComponent().path,
          try Codec.read(file).width == 128
        else { throw CocoaError(.fileReadCorruptFile) }
      }
      if !pick { try FileManager.default.removeItem(at: cache) }
      report("PASS export pick=\(pick) \(file.path)")
    }

    // Exercise the installed Carbon handler without posting system-wide input.
    static func dispatchCheck(_ manager: HotKeyManager) throws {
      guard manager.count == defaultKeys.count, manager.values == ActionRegistry.baseline,
        manager.errors.isEmpty
      else { throw CocoaError(.featureUnsupported) }
      var received = [String]()
      manager.recording = { received.append($0) }
      defer { manager.recording = nil }
      for key in defaultKeys {
        guard let token = manager.testToken(for: key) else { throw CocoaError(.featureUnsupported) }
        var identifier = EventHotKeyID(signature: 0x5150_4153, id: token)
        var event: EventRef?
        guard
          CreateEvent(
            nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed),
            GetCurrentEventTime(), 0, &event) == noErr, let event
        else { throw CocoaError(.featureUnsupported) }
        defer { ReleaseEvent(event) }
        guard
          SetEventParameter(
            event, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID),
            MemoryLayout<EventHotKeyID>.size, &identifier) == noErr,
          SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr
        else { throw CocoaError(.featureUnsupported) }
      }
      guard received == defaultKeys else { throw CocoaError(.featureUnsupported) }
      report("PASS Carbon registration and in-process dispatch: \(received)")
    }

    static func interactive(_ env: AppEnvironment, pid: pid_t) async throws {
      guard let screen = NSScreen.screens.first,
        let app = NSRunningApplication(processIdentifier: pid),
        app.bundleIdentifier == AppIdentity.defaultBundleIdentifier + ".test.QPScrollReceiver",
        let window = ScrollTarget.ordered().first(where: { $0.pid == pid }),
        window.bounds.size == CGSize(width: 620, height: 472)
      else { throw CocoaError(.fileReadUnknown) }
      let scale = screen.backingScaleFactor
      let rect = CGRect(
        x: (window.bounds.minX - screen.frame.minX) * scale,
        y: (screen.frame.height - window.bounds.maxY) * scale,
        width: 620 * scale, height: 472 * scale)
      let auto = ProcessInfo.processInfo.environment["QP_TEST_AUTO"] == "1"
      let manual = ScrollDriver(available: { _, _ in false }, advance: { _, _, _ in false })
      let model = ScrollController(display: screen, rect: rect, driver: auto ? .system : manual, environment: env)
      guard model.target == window, model.automatic == auto else { throw CocoaError(.featureUnsupported) }
      if auto {
        defer {
          model.close()
          env.agent.end()
        }
        env.agent.scrolling = model
        model.present()
        for _ in 0..<300 {
          try await Task.sleep(for: .milliseconds(100))
          if let editor = env.agent.panels.first?.contentView as? Editor, let image = editor.crop() {
            report("Auto result \(image.width)x\(image.height) accepted=\(model.run.accepted)")
            guard image.width == Int(620 * scale), image.height == Int(1672 * scale) else {
              throw CocoaError(.fileReadCorruptFile)
            }
            report("PASS automatic scroll")
            return
          }
          if model.paused || app.isTerminated {
            report(model.hint)
            throw CocoaError(.userCancelled)
          }
        }
        report("Automatic timeout \(model.hint) frames=\(model.frames)")
        throw CocoaError(.userCancelled)
      }
      let keys = env.agent.hotkeys
      var seen = Set<String>()
      keys.recording = { key in
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
        seen.insert(key)
        report("Hotkey \(key) received while receiver frontmost")
      }
      defer {
        keys.recording = nil
        model.close()
      }
      report("Registered \(keys.count) keys, errors \(keys.errors)")
      guard keys.count == defaultKeys.count, keys.values == ActionRegistry.baseline else {
        throw CocoaError(.featureUnsupported)
      }
      model.present()
      var verified = false
      var previous = 0
      for _ in 0..<1800 {
        try await Task.sleep(for: .milliseconds(100))
        if model.paused || model.automatic || app.isTerminated { throw CocoaError(.userCancelled) }
        if model.stitchedHeight != previous {
          previous = model.stitchedHeight
          report("Manual frames=\(model.frames) height=\(previous)")
        }
        if !verified, previous == Int(1672 * scale),
          let image = await model.assembler.result(), image.width == Int(620 * scale),
          image.height == previous
        {
          report("PASS manual \(image.width)x\(image.height) keys=\(seen.sorted())")
          verified = true
        }
        if verified && seen.isSuperset(of: defaultKeys) {
          report("PASS all five global shortcuts")
          return
        }
      }
      throw CocoaError(.userCancelled)
    }
  }
#endif

package import AppKit
public import Foundation
import OSLog

extension Notification.Name { static let shotsChanged = Notification.Name("QuanPasteShotsChanged") }
package let defaultKeys = ["A", "S", "H", "C", "R"]
package func validKeys(_ s: String) -> [String]? {
  Rules.keys(text: s)?.components(separatedBy: ",")
}

package final class Legacy: NSObject, XMLParserDelegate {
  var key: String?, value = "", entries = [String: String]()
  package func parser(
    _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
    qualifiedName: String?, attributes attrs: [String: String]
  ) {
    if name == "entry" {
      key = attrs["key"]
      value = ""
    }
  }
  package func parser(_ parser: XMLParser, foundCharacters text: String) {
    if key != nil { value += text }
  }
  package func parser(
    _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
  ) {
    if name == "entry", let k = key {
      entries[k] = value
      key = nil
    }
  }
  package func migrate(_ url: URL, _ prefs: UserDefaults) {
    guard !prefs.bool(forKey: "migrated02") else { return }
    if FileManager.default.fileExists(atPath: url.path) {
      let data: Data
      do {
        data = try Data(contentsOf: url)
      } catch {
        Log.app.warning("Failed to read legacy settings.xml: \(error.localizedDescription, privacy: .public)")
        return
      }
      guard data.count < 1_000_000 else {
        Log.app.warning("Legacy settings.xml exceeds size limit (\(data.count, privacy: .public) bytes)")
        return
      }
      let p = XMLParser(data: data)
      p.shouldResolveExternalEntities = false
      p.externalEntityResolvingPolicy = .never
      p.delegate = self
      guard p.parse(), p.parserError == nil else {
        Log.app.warning(
          "Failed to parse legacy settings.xml: \(p.parserError?.localizedDescription ?? "unknown", privacy: .public)")
        return
      }
    }
    for (k, allowed) in [
      "theme": ["Auto", "Light", "Dark"], "format": ["PNG", "JPEG", "WEBP"],
      "mode": ["LOSSLESS", "LOSSY"],
    ] {
      if let v = entries[k], allowed.contains(v) { prefs.set(v, forKey: k) }
    }
    if let v = entries["history"].flatMap(Bool.init) { prefs.set(v, forKey: "history") }
    if let v = entries["limit"].flatMap(Int.init), v > 0 { prefs.set(v, forKey: "limit") }
    if let v = entries["quality"].flatMap(Int.init), (1...100).contains(v) {
      prefs.set(v, forKey: "quality")
    }
    if let v = entries["path"], v.hasPrefix("/") { prefs.set(v, forKey: "path") }
    let old = prefs.stringArray(forKey: "keys")?.joined(separator: ",") ?? ""
    prefs.set(validKeys(old) ?? validKeys(entries["keys"] ?? "") ?? defaultKeys, forKey: "keys")
    prefs.set(true, forKey: "migrated02")
    Log.app.info("Completed legacy settings migration (entries=\(self.entries.count, privacy: .public))")
  }
}

package final class Delegate: NSObject, NSApplicationDelegate {
  let environment: AppEnvironment
  package init(environment: AppEnvironment = .current) {
    self.environment = environment
    super.init()
  }
  package func applicationWillTerminate(_ notification: Notification) {
    environment.agent.pinManager.saveSession()
    environment.agent.pinManager.disk.sync {}
  }
  package func applicationDidFinishLaunching(_ notification: Notification) {
    let agent = environment.agent
    let prefs = environment.preferences
    Log.app.info("QuanPaste launching")
    guard startChannel(environment: environment) else {
      Log.app.notice("Exiting because single-instance channel was not acquired")
      NSApp.terminate(nil)
      return
    }
    Legacy().migrate(environment.dataRoot.appendingPathComponent("settings.xml"), prefs)
    prefs.register(defaults: [
      "history": true, "quality": 90, "limit": 100, "path": environment.picturesPath,
      "format": "PNG", "theme": "Auto", "mode": "LOSSLESS",
    ])
    #if QUAN_SANDBOX
      do {
        try Export.refreshFolder(prefs)
      } catch {
        Log.export.warning("Saved export folder unavailable: \(error.localizedDescription, privacy: .private)")
      }
      ImageTransfer.refreshExternalApp(prefs)
    #endif
    agent.start()
    #if QUAN_SANDBOX_TEST
      if let mode = ProcessInfo.processInfo.environment["QP_TEST_INPUT"] {
        SandboxWorkflow.probeInput(request: mode == "request")
        NSApp.terminate(nil)
        return
      }
      if ProcessInfo.processInfo.environment["QP_TEST_HOTKEYS"] == "1" {
        do {
          try SandboxWorkflow.dispatchCheck(agent.hotkeys)
        } catch { SandboxWorkflow.report("FAIL: " + String(describing: error)) }
        NSApp.terminate(nil)
        return
      }
      if let raw = ProcessInfo.processInfo.environment["QP_TEST_RECEIVER"], let pid = pid_t(raw) {
        Task {
          do {
            try await SandboxWorkflow.interactive(environment, pid: pid)
          } catch { SandboxWorkflow.report("FAIL: " + String(describing: error)) }
          NSApp.terminate(nil)
        }
        return
      }
    #endif
    agent.windowsUI.theme()
    if prefs.bool(forKey: "restorePins") {
      agent.pinManager.enableRestoration(true, load: true)
    }
    environment.historyIndex.start()
    let transfersDir = environment.transfersDirectory
    Task.detached(priority: .utility) { ImageTransfer.purge(in: transfersDir) }
    if LaunchArguments.current.values.contains("--settings") { agent.windowsUI.open(false) }
  }
}

// On macOS 27 even the first status-only update initializes the text input
// context and Writing Tools. Keep the normal event loop and update notifications,
// but defer that work until AppKit has a window other than our status item.
package final class MenuApplication: NSApplication {
  package var environment: AppEnvironment = .current
  private var menuOnly = true

  override package func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, environment.agent.hotkeys.recording == nil,
      let text = (event.window ?? keyWindow)?.firstResponder as? NSTextView,
      TextCommands.handle(event, in: text, board: environment.pasteboard)
    {
      return
    }
    super.sendEvent(event)
  }

  override package func updateWindows() {
    let statusWindow = environment.agent.status?.button?.window
    guard menuOnly, windows.allSatisfy({ $0 === statusWindow }) else {
      menuOnly = false
      super.updateWindows()
      return
    }
    setWindowsNeedUpdate(false)
    NotificationCenter.default.post(name: NSApplication.willUpdateNotification, object: self)
    statusWindow?.update()
    NotificationCenter.default.post(name: NSApplication.didUpdateNotification, object: self)
  }
}

@MainActor public func runApplication() {
  runApplication(environment: .current)
}

@MainActor package func runApplication(environment: AppEnvironment) {
  let application = MenuApplication.shared
  (application as? MenuApplication)?.environment = environment
  let delegate = Delegate(environment: environment)
  application.delegate = delegate
  withExtendedLifetime(delegate) { application.run() }
}

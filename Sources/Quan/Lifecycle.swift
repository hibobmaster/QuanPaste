import AppKit
public import Foundation

extension Notification.Name { static let shotsChanged = Notification.Name("QuanPasteShotsChanged") }
let defaultKeys = ["A", "S", "H", "C", "R"]
func validKeys(_ s: String) -> [String]? {
  Rules.keys(text: s)?.components(separatedBy: ",")
}

final class Legacy: NSObject, XMLParserDelegate {
  var key: String?, value = "", entries = [String: String]()
  func parser(
    _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
    qualifiedName: String?, attributes attrs: [String: String]
  ) {
    if name == "entry" {
      key = attrs["key"]
      value = ""
    }
  }
  func parser(_ parser: XMLParser, foundCharacters text: String) { if key != nil { value += text } }
  func parser(
    _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
  ) {
    if name == "entry", let k = key {
      entries[k] = value
      key = nil
    }
  }
  func migrate(_ url: URL, _ prefs: UserDefaults) {
    guard !prefs.bool(forKey: "migrated02") else { return }
    if FileManager.default.fileExists(atPath: url.path) {
      guard let data = try? Data(contentsOf: url), data.count < 1_000_000 else { return }
      let p = XMLParser(data: data)
      p.shouldResolveExternalEntities = false
      p.externalEntityResolvingPolicy = .never
      p.delegate = self
      guard p.parse(), p.parserError == nil else { return }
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
  }
}

public typealias IntentVerification = @MainActor (String, URL) async throws -> Void

final class Delegate: NSObject, NSApplicationDelegate {
  var verifyIntent: IntentVerification?
  func applicationWillTerminate(_ notification: Notification) {
    app.pinManager.saveSession()
    app.pinManager.disk.sync {}
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    let launch = LaunchArguments.current
    let args = launch.values
    if launch.mode == .workflow {
      Task { @MainActor in
        NSApp.setActivationPolicy(.accessory)
        do {
          try await WorkflowCheck.run(verifyIntent: verifyIntent)
          print("Workflow OK")
          NSApp.terminate(nil)
        } catch {
          FileHandle.standardError.write(
            Data(("Workflow failed: " + error.localizedDescription + "\n").utf8))
          exit(1)
        }
      }
      return
    }
    let verifying = launch.mode == .ui
    if verifying && !VerificationScope.isIsolated {
      FileHandle.standardError.write(Data("Missing isolated UI test storage.\n".utf8))
      exit(1)
    }
    let interactiveTest = verifying && args.contains("--interactive")
    if interactiveTest {
      guard VerificationScope.current?.beginInteractive(reserving: LocalChannel()) == true else {
        FileHandle.standardError.write(Data("Quit other instances before interactive testing.\n".utf8))
        exit(1)
      }
    } else if !verifying, !startChannel() {
      NSApp.terminate(nil)
      return
    }
    Legacy().migrate(dataRoot.appendingPathComponent("settings.xml"), defaults)
    defaults.register(defaults: [
      "history": true, "quality": 90, "limit": 100, "path": pictures, "format": "PNG",
      "theme": "Auto", "mode": "LOSSLESS",
    ])
    app.start()
    app.windowsUI.theme()
    if !verifying, defaults.bool(forKey: "restorePins") {
      app.pinManager.enableRestoration(true, load: true)
    }
    HistoryIndex.shared.start()
    Task.detached(priority: .utility) { ImageTransfer.purge() }
    if verifying {
      // Keep a real menu application available to system Shortcuts and a
      // separate CLI client, without opening a user's database or socket.
      if interactiveTest, let scope = VerificationScope.current {
        app.status.button?.toolTip = "QuanPaste · UI Test"
        let line = "UI test session " + scope.session.uuidString + "\n"
        FileHandle.standardOutput.write(Data(line.utf8))
        DispatchQueue.main.asyncAfter(deadline: .now() + 900) {
          MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
        return
      }
      Task { @MainActor in
        print(
          "screens", NSScreen.screens.count, "capture", CGPreflightScreenCaptureAccess(), "AX",
          AXIsProcessTrusted(), "keys", app.hotkeys.count)
        if args.contains("--startup-only") {
          NSApp.terminate(nil)
          return
        }
        let measure = args.contains("--measure")
        if measure { await measureIdle("startup") }
        if CGPreflightScreenCaptureAccess() {
          for _ in 0..<10 {
            let now = CFAbsoluteTimeGetCurrent()
            await app.capture(false, measuring: true)
            guard !app.panels.isEmpty else {
              print("capture failed")
              exit(1)
            }
            print("capture ms", (CFAbsoluteTimeGetCurrent() - now) * 1000)
            app.end()
          }
          if measure { await measureIdle("capture") }
        }
        for gallery in [false, true] {
          guard let menu = app.statusMenu,
            let index = menu.items.firstIndex(where: { $0.tag == (gallery ? 4 : 5) })
          else { exit(1) }
          menu.performActionForItem(at: index)
          try? await Task.sleep(for: .milliseconds(450))
          guard
            let window = NSApp.windows.first(where: {
              $0.isVisible && $0.styleMask.contains(.titled)
            })
          else { exit(1) }
          window.close()
          if measure { await measureIdle(gallery ? "history" : "settings") }
        }
        if measure && args.contains("--idle-minute") {
          await measureIdle("idle-60s", seconds: 60)
        }
        if !measure { try? await Task.sleep(for: .seconds(2)) }
        NSApp.terminate(nil)
      }
    }
    if args.contains("--settings") { app.windowsUI.open(false) }
    if args.contains("--measure") {
      FileHandle.standardOutput.write(Data("ready\n".utf8))
    }
  }
}

// On macOS 27 even the first status-only update initializes the text input
// context and Writing Tools. Keep the normal event loop and update notifications,
// but defer that work until AppKit has a window other than our status item.
private final class MenuApplication: NSApplication {
  private var menuOnly = true

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, app.hotkeys.recording == nil,
      let text = (event.window ?? keyWindow)?.firstResponder as? NSTextView,
      TextCommands.handle(event, in: text)
    {
      return
    }
    super.sendEvent(event)
  }

  override func updateWindows() {
    let statusWindow = app.status?.button?.window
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

@MainActor public func runApplication(verifyIntent: IntentVerification? = nil) {
  let application = MenuApplication.shared
  let delegate = Delegate()
  delegate.verifyIntent = verifyIntent
  application.delegate = delegate
  withExtendedLifetime(delegate) { application.run() }
}

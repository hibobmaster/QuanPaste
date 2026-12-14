import AppKit
import QuanPasteCore

extension Notification.Name { static let shotsChanged = Notification.Name("QuanPasteShotsChanged") }
let defaultKeys = ["A", "S", "H", "C", "R"]
func validKeys(_ s: String) -> [String]? {
  Rules.shared.keys(text: s)?.components(separatedBy: ",")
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

final class Delegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    Legacy().migrate(dataRoot.appendingPathComponent("settings.xml"), defaults)
    defaults.register(defaults: [
      "history": true, "quality": 90, "limit": 100, "path": pictures, "format": "PNG",
      "theme": "Auto", "mode": "LOSSLESS",
    ])
    app.start()
    app.windowsUI.theme()
    if CommandLine.arguments.contains("--verify-ui") {
      Task { @MainActor in
        print(
          "screens", NSScreen.screens.count, "capture", CGPreflightScreenCaptureAccess(), "AX",
          AXIsProcessTrusted(), "keys", app.keys.count)
        for gallery in [false, true] {
          app.windowsUI.open(gallery)
          try? await Task.sleep(for: .milliseconds(450))
          guard
            let window = NSApp.windows.first(where: {
              $0.isVisible && $0.styleMask.contains(.titled)
            })
          else { exit(1) }
          window.close()
        }
        if CGPreflightScreenCaptureAccess() {
          for _ in 0..<10 {
            let now = CFAbsoluteTimeGetCurrent()
            await app.capture(false, measuring: true)
            guard !app.panels.isEmpty else {
              print("capture failed")
              break
            }
            print("capture ms", (CFAbsoluteTimeGetCurrent() - now) * 1000)
            app.end()
          }
        }
        try? await Task.sleep(for: .seconds(2))
        NSApp.terminate(nil)
      }
    }
    if CommandLine.arguments.contains("--settings") { app.windowsUI.open(false) }
    if CommandLine.arguments.contains("--measure") {
      FileHandle.standardOutput.write(Data("ready\n".utf8))
    }
  }
}
public func runApplication() {
  let application = NSApplication.shared
  let delegate = Delegate()
  application.delegate = delegate
  withExtendedLifetime(delegate) { application.run() }
}

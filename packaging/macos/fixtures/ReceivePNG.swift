import AppKit
import CryptoKit

// Temporary local application for the NSWorkspace handoff test. Never shipped.
final class Receiver: NSObject, NSApplicationDelegate {
  func application(_ application: NSApplication, open urls: [URL]) {
    defer { application.terminate(nil) }
    guard urls.count == 1, let url = urls.first, url.isFileURL,
      url.deletingLastPathComponent().lastPathComponent == "QuanPaste-Transfers",
      url.pathExtension == "png", url.lastPathComponent.hasPrefix("QuanPaste-"),
      let bytes = try? Data(contentsOf: url), NSImage(data: bytes) != nil
    else { return }
    let output = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("digest")
    try? Data(SHA256.hash(data: bytes)).write(to: output, options: .atomic)
  }
}

let application = NSApplication.shared
let receiver = Receiver()
application.setActivationPolicy(.prohibited)
application.delegate = receiver
DispatchQueue.main.asyncAfter(deadline: .now() + 10) { NSApp.terminate(nil) }
withExtendedLifetime(receiver) { application.run() }

package import AppKit
package import Foundation
import Quan

package typealias IntentVerification = @MainActor (String, URL) async throws -> Void

private final class VerificationDelegate: NSObject, NSApplicationDelegate {
  var verifyIntent: IntentVerification?
  func applicationWillTerminate(_ notification: Notification) {
    let app = AppEnvironment.current.agent
    app.pinManager.saveSession()
    app.pinManager.disk.sync {}
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    let launch = VerificationLaunchArguments.current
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
    let env = AppEnvironment.current
    let app = env.agent
    let defaults = env.preferences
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
    } else if !verifying, !startChannel(environment: env) {
      NSApp.terminate(nil)
      return
    }
    Legacy().migrate(env.dataRoot.appendingPathComponent("settings.xml"), defaults)
    defaults.register(defaults: [
      "history": true, "quality": 90, "limit": 100, "path": env.picturesPath, "format": "PNG",
      "theme": "Auto", "mode": "LOSSLESS",
    ])
    app.start()
    app.windowsUI.theme()
    if !verifying, defaults.bool(forKey: "restorePins") {
      app.pinManager.enableRestoration(true, load: true)
    }
    env.historyIndex.start()
    let transfersDirectory = env.transfersDirectory
    Task.detached(priority: .utility) { ImageTransfer.purge(in: transfersDirectory) }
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

@MainActor package func runVerificationApplication(verifyIntent: IntentVerification? = nil) {
  let application = MenuApplication.shared
  let delegate = VerificationDelegate()
  delegate.verifyIntent = verifyIntent
  application.delegate = delegate
  withExtendedLifetime(delegate) { application.run() }
}

package func runVerificationCommandLine(_ arguments: [String]) async -> Int32 {
  var args = arguments
  var verification: UUID?
  if args.first == "--verify-command" {
    guard args.count > 2, let id = UUID(uuidString: args[1]) else {
      return CommandFailure.usage.rawValue
    }
    verification = id
    args.removeFirst(2)
  }
  let channel = verification.map(LocalChannel.verification) ?? LocalChannel()
  let allowLaunch = verification == nil
  return await runCommandLine(args, channel: channel, allowLaunch: allowLaunch)
}

import AppKit

/// The executable and all lazily initialized storage must agree on the launch mode.
/// macOS may put its own arguments before the requested verification command.
package struct LaunchArguments {
  package enum Mode { case application, command, smoke, fixture, ui, workflow, verificationCommand }
  package static let current = Self(Array(CommandLine.arguments.dropFirst()))
  package let mode: Mode
  package let values: [String]
  var isolated: Bool { mode != .application && mode != .command }

  init(_ arguments: [String]) {
    func isDefault(_ flag: String) -> Bool {
      flag.hasPrefix("-Apple") || flag.hasPrefix("-NS")
    }
    var args = arguments[...]
    while let first = args.first {
      if first.hasPrefix("-psn_") {
        args = args.dropFirst()
      } else if isDefault(first) {
        args = args.dropFirst()
        if let value = args.first, !value.hasPrefix("--"), !value.hasPrefix("-psn_"),
          !isDefault(value)
        {
          args = args.dropFirst()
        }
      } else {
        break
      }
    }
    values = Array(args)
    switch args.first {
    case "--test": mode = .smoke
    case "--scroll-fixture": mode = .fixture
    case "--verify-command": mode = .verificationCommand
    case "--verify-workflow": mode = .workflow
    case "--verify-ui": mode = .ui
    case "--measure" where args.contains("--verify-ui"): mode = .ui
    case "--measure" where args.dropFirst().allSatisfy({ $0 == "--settings" }):
      mode = .application
    case nil: mode = .application
    default: mode = .command
    }
  }
}

/// Signed smoke/UI checks use the same bundle ID and signing identity as the
/// installed app. Never run their migrations, exports or paste operations on user data.
final class VerificationScope {
  static let current: VerificationScope? = {
    let testing =
      ProcessInfo.processInfo.processName == "xctest"
      || NSClassFromString("XCTestCase") != nil
      || Bundle.allBundles.contains { $0.bundleURL.pathExtension == "xctest" }
    guard testing || LaunchArguments.current.isolated else { return nil }
    atexit { VerificationScope.current?.cleanup() }
    return VerificationScope()
  }()
  @MainActor static var isIsolated: Bool {
    guard let scope = current else { return false }
    return dataRoot == scope.root && defaults === scope.preferences && actionPasteboard.name != .general
  }
  let session = UUID()
  var interactiveChannel: LocalChannel { .verification(session) }
  private var reservation: LocalChannel?
  let suite: String
  let preferences: UserDefaults
  let root: URL
  private var board: NSPasteboard?
  init() {
    let name = "QuanPasteVerification-" + UUID().uuidString
    suite = name
    preferences = UserDefaults(suiteName: name)!
    root = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
  }
  func pasteboard() -> NSPasteboard {
    if let board { return board }
    let result = NSPasteboard.withUniqueName()
    board = result
    return result
  }
  @MainActor func beginInteractive(reserving channel: LocalChannel) -> Bool {
    guard reservation == nil, (try? channel.reserve()) != nil, startChannel(interactiveChannel)
    else { return false }
    reservation = channel
    return true
  }
  func cleanup() {
    if reservation != nil {
      try? FileManager.default.removeItem(at: interactiveChannel.root)
      reservation = nil
    }
    board?.releaseGlobally()
    board = nil
    preferences.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: root)
  }
}

let actionPasteboard = VerificationScope.current?.pasteboard() ?? NSPasteboard.general

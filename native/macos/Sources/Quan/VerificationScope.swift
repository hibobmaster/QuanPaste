import AppKit

/// Signed smoke/UI checks use the same bundle ID and signing identity as the
/// installed app. Never run their migrations, exports or paste operations on user data.
final class VerificationScope {
  static let current: VerificationScope? = {
    let mode = CommandLine.arguments.dropFirst().first ?? ""
    let testing =
      ProcessInfo.processInfo.processName == "xctest"
      || NSClassFromString("XCTestCase") != nil
      || Bundle.allBundles.contains { $0.bundleURL.pathExtension == "xctest" }
    guard
      testing
        || ["--test", "--verify-command", "--verify-ui", "--verify-workflow", "--scroll-fixture"]
          .contains(mode)
        || (mode == "--measure" && CommandLine.arguments.contains("--verify-ui"))
    else { return nil }
    atexit { VerificationScope.current?.cleanup() }
    return VerificationScope()
  }()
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

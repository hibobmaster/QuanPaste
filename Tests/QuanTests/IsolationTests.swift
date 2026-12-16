import AppKit
import XCTest

@testable import Quan

final class IsolationTests: XCTestCase {
  func testVerificationLaunchWithSystemDefaultsUsesTemporaryStorage() {
    let system = ["-psn_0_1234", "-AppleLanguages", "(zh-Hans)", "-NSFoo", "-1"]
    let commands: [([String], LaunchArguments.Mode)] = [
      (["--verify-ui", "--startup-only"], .ui),
      (["--verify-ui", "--interactive"], .ui),
      (["--measure", "--verify-ui", "--idle-minute"], .ui),
      (["--verify-workflow", "--scroll-receiver", "42", "stall"], .workflow),
      (["--verify-command", UUID().uuidString, "capture", "--scroll"], .verificationCommand),
      (["--scroll-fixture"], .fixture),
      (["--test"], .smoke),
    ]
    for (command, mode) in commands {
      for prefix in [[], system, ["-AppleLanguages", "(en)"], ["-NSFoo"]] {
        let launch = LaunchArguments(prefix + command)
        XCTAssertEqual(launch.mode, mode)
        XCTAssertEqual(launch.values, command)
        XCTAssertTrue(launch.isolated)
      }
    }
  }

  func testApplicationDefaultsAndCommandValuesKeepTheirOriginalMeaning() {
    for options in [
      [], ["-psn_0_123"], ["-AppleLanguages", "(en)"], ["--measure"], ["--measure", "--settings"],
    ] {
      let launch = LaunchArguments(options)
      XCTAssertEqual(launch.mode, .application)
      XCTAssertFalse(launch.isolated)
    }
    for command in [
      ["--settings"], ["history", "--search", "--verify-ui"], ["pin", "--file", "--test"],
      ["history", "--search", "-NSFoo"],
    ] {
      let launch = LaunchArguments(command)
      XCTAssertEqual(launch.mode, .command)
      XCTAssertEqual(launch.values, command)
      XCTAssertFalse(launch.isolated)
    }
    // An invalid combination should fail parsing instead of opening the regular history.
    let malformed = LaunchArguments(["--measure", "--verify-workflow"])
    XCTAssertEqual(malformed.mode, .command)
    XCTAssertThrowsError(try CommandRequest.parse(malformed.values))
  }

  @MainActor func testInteractiveVerificationOwnsOnlyItsTemporarySocket() throws {
    let original = app.channel
    let scope = VerificationScope()
    let root = scope.interactiveChannel.root
    let other = LocalChannel.verification(UUID())
    defer {
      try? FileManager.default.removeItem(at: other.root)
      app.channel = original
      scope.cleanup()
    }
    XCTAssertNotEqual(root, LocalChannel().root)
    XCTAssertTrue(scope.beginInteractive(reserving: LocalChannel(root: other.root)))
    XCTAssertFalse(scope.beginInteractive(reserving: LocalChannel(root: other.root)))
    XCTAssertThrowsError(try other.serve { _, _ in }) { error in
      guard case LocalChannel.Failure.occupied = error else { return XCTFail() }
    }
    XCTAssertFalse(
      FileManager.default.fileExists(atPath: other.root.appendingPathComponent("command.sock").path)
    )
    XCTAssertEqual(app.channel?.root, root)
    XCTAssertTrue(
      FileManager.default.fileExists(atPath: root.appendingPathComponent("command.sock").path))
    app.channel = original
    scope.cleanup()
    XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    XCTAssertNoThrow(try other.reserve())
    XCTAssertFalse(VerificationScope().beginInteractive(reserving: LocalChannel(root: other.root)))
    XCTAssertTrue(app.channel === original)
  }
  @MainActor func testAutomaticChecksAreIsolated() async throws {
    let scope = try XCTUnwrap(VerificationScope.current)
    XCTAssertTrue(VerificationScope.isIsolated)
    XCTAssertTrue(scope.preferences === defaults)
    XCTAssertEqual(dataRoot, scope.root)
    let sharedRoot = await Store.shared.root
    XCTAssertEqual(sharedRoot, scope.root)
    XCTAssertTrue(pictures.hasPrefix(scope.root.path + "/"))
    XCTAssertTrue(PinArchive.live.directory.path.hasPrefix(scope.root.path + "/"))
    XCTAssertTrue(ImageTransfer.directory.path.hasPrefix(scope.root.path + "/"))
    XCTAssertNotEqual(actionPasteboard.name, .general)
    let temp = VerificationScope()
    temp.preferences.set(true, forKey: "history")
    try FileManager.default.createDirectory(at: temp.root, withIntermediateDirectories: true)
    temp.cleanup()
    XCTAssertFalse(temp.preferences.bool(forKey: "history"))
    XCTAssertFalse(FileManager.default.fileExists(atPath: temp.root.path))
  }
}

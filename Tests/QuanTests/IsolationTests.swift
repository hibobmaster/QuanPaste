import AppKit
import QuanVerification
import XCTest

@testable import Quan

final class IsolationTests: XCTestCase {
  func testVerificationLaunchWithSystemDefaultsUsesTemporaryStorage() {
    let system = ["-psn_0_1234", "-AppleLanguages", "(zh-Hans)", "-NSFoo", "-1"]
    let commands: [([String], VerificationLaunchArguments.Mode)] = [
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
        let launch = VerificationLaunchArguments(prefix + command)
        XCTAssertEqual(launch.mode, mode)
        XCTAssertEqual(launch.values, command)
        XCTAssertTrue(launch.isolated)
      }
    }
  }

  func testProductionLaunchRejectsVerificationFlags() {
    for flag in [
      ["--test"],
      ["--scroll-fixture"],
      ["--verify-ui"],
      ["--verify-ui", "--interactive"],
      ["--verify-workflow"],
      ["--verify-command", UUID().uuidString, "capture"],
      ["--measure", "--verify-ui"],
    ] {
      let launch = LaunchArguments(flag)
      XCTAssertEqual(launch.mode, .command)
      XCTAssertThrowsError(try CommandRequest.parse(launch.values))
    }
  }

  func testApplicationDefaultsAndCommandValuesKeepTheirOriginalMeaning() {
    for options in [
      [], ["-psn_0_123"], ["-AppleLanguages", "(en)"],
    ] {
      let launch = LaunchArguments(options)
      XCTAssertEqual(launch.mode, .application)
    }
    for command in [
      ["--settings"], ["history", "--search", "--verify-ui"], ["pin", "--file", "--test"],
      ["history", "--search", "-NSFoo"],
    ] {
      let launch = LaunchArguments(command)
      XCTAssertEqual(launch.mode, .command)
      XCTAssertEqual(launch.values, command)
    }
    let malformed = LaunchArguments(["--measure", "--verify-workflow"])
    XCTAssertEqual(malformed.mode, .command)
    XCTAssertThrowsError(try CommandRequest.parse(malformed.values))
  }

  @MainActor func testInteractiveVerificationOwnsOnlyItsTemporarySocket() throws {
    let app = AppEnvironment.current.agent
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
    let env = AppEnvironment.current
    XCTAssertTrue(VerificationScope.isIsolated)
    XCTAssertTrue(env.isEphemeral)
    XCTAssertTrue(scope.preferences === env.preferences)
    XCTAssertEqual(env.dataRoot, scope.root)
    let sharedRoot = await env.store.root
    XCTAssertEqual(sharedRoot, scope.root)
    XCTAssertTrue(env.picturesPath.hasPrefix(scope.root.path + "/"))
    XCTAssertTrue(env.pinArchive.directory.path.hasPrefix(scope.root.path + "/"))
    XCTAssertTrue(env.transfersDirectory.path.hasPrefix(scope.root.path + "/"))
    XCTAssertNotEqual(env.pasteboard.name, .general)
    let temp = VerificationScope()
    temp.preferences.set(true, forKey: "history")
    try FileManager.default.createDirectory(at: temp.root, withIntermediateDirectories: true)
    temp.cleanup()
    XCTAssertFalse(temp.preferences.bool(forKey: "history"))
    XCTAssertFalse(FileManager.default.fileExists(atPath: temp.root.path))
  }

  @MainActor func testMultipleAppEnvironmentsAreIndependent() async throws {
    let envA = AppEnvironment.ephemeral(prefix: "QuanPasteEnvA")
    let envB = AppEnvironment.ephemeral(prefix: "QuanPasteEnvB")
    defer {
      envA.cleanup()
      envB.cleanup()
    }

    XCTAssertTrue(envA !== envB)
    XCTAssertTrue(envA.preferences !== envB.preferences)
    XCTAssertNotEqual(envA.dataRoot, envB.dataRoot)
    XCTAssertNotEqual(envA.picturesPath, envB.picturesPath)
    XCTAssertNotEqual(envA.transfersDirectory, envB.transfersDirectory)
    XCTAssertTrue(envA.store !== envB.store)
    XCTAssertNotEqual(envA.pinArchive.directory, envB.pinArchive.directory)
    XCTAssertTrue(envA.pasteboard !== envB.pasteboard)
    XCTAssertTrue(envA.historyIndex !== envB.historyIndex)
    XCTAssertTrue(envA.agent !== envB.agent)

    envA.preferences.set("custom-value", forKey: "isolationProbe")
    XCTAssertNil(envB.preferences.string(forKey: "isolationProbe"))

    let ctx = try XCTUnwrap(RenderPipeline.bitmap(32, 32))
    let img = try XCTUnwrap(ctx.makeImage())
    let id = UUID().uuidString.lowercased()
    try await envA.store.add(img, limit: 10, id: id)
    let idsA = try await envA.store.ids()
    let idsB = try await envB.store.ids()
    XCTAssertEqual(idsA, [id])
    XCTAssertTrue(idsB.isEmpty)
  }

  func testSmokePasses() async throws {
    try await smoke()
  }
}

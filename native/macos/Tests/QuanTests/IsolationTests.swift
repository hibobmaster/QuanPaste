import AppKit
import XCTest

@testable import Quan

final class IsolationTests: XCTestCase {
  @MainActor func testInteractiveVerificationOwnsOnlyItsTemporarySocket() throws {
    let original = app.channel
    let scope = VerificationScope()
    let root = scope.interactiveChannel.root
    defer {
      app.channel = original
      scope.cleanup()
    }
    XCTAssertNotEqual(root, LocalChannel().root)
    XCTAssertTrue(scope.beginInteractive())
    XCTAssertFalse(scope.beginInteractive())
    XCTAssertEqual(app.channel?.root, root)
    XCTAssertTrue(
      FileManager.default.fileExists(atPath: root.appendingPathComponent("command.sock").path))
    app.channel = original
    scope.cleanup()
    XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
  }
  @MainActor func testAutomaticChecksAreIsolated() async throws {
    let scope = try XCTUnwrap(VerificationScope.current)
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

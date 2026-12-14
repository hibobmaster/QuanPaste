import AppKit
import XCTest

@testable import Quan

final class IsolationTests: XCTestCase {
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

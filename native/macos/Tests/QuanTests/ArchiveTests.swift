import AppKit
import XCTest

@testable import Quan

final class ArchiveTests: XCTestCase {
  @MainActor func testRestoreAndClear() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let archive = PinArchive(directory: url)
    defer { try? archive.clear() }
    let pb = NSPasteboard.withUniqueName()
    defer { pb.releaseGlobally() }
    pb.setString("#AABBCC", forType: .string)
    let pin = try XCTUnwrap(app.pinInput(pb))
    defer { pin.closePin() }
    XCTAssertEqual(pin.card, 0xAABBCC)
    pin.groupName = "Colors"
    pin.transform.flip = true
    let state = try XCTUnwrap(PinState(pin))
    try archive.write(state, image: XCTUnwrap(pin.base))
    let saved = try XCTUnwrap(archive.load().first)
    XCTAssertEqual(saved.0.card, pin.card)
    XCTAssertEqual(saved.0.group, "Colors")
    XCTAssertTrue(saved.0.style.flip)
    XCTAssertGreaterThan(saved.1.width, 0)
    try archive.remove(pin.id)
    XCTAssertTrue(try archive.load().isEmpty)
    try archive.write(state, image: XCTUnwrap(pin.base))
    try archive.clear()
    XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
  }
  @MainActor func testClosingPinRemovesRecoveryFiles() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let archive = PinArchive(directory: dir)
    let manager = app.pinManager
    XCTAssertNil(manager.archive)
    manager.enableRestoration(true, archive: archive)
    defer { manager.enableRestoration(false, archive: archive) }
    let p = app.pin(Pin.swatch(0xaabbcc))
    p.groupName = "Design"
    manager.saveSession()
    manager.disk.sync {}
    XCTAssertEqual(try archive.load().first?.0.group, "Design")
    p.closePin()
    XCTAssertTrue(try archive.load().isEmpty)
    XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)
  }
  func testScreenChanges() {
    let frame = CGRect(x: 5000, y: 5000, width: 1800, height: 450)
    let screen = CGRect(x: -900, y: 0, width: 900, height: 720)
    let actual = PinState.fit(frame, within: [screen])
    XCTAssertTrue(screen.contains(actual))
    XCTAssertEqual(actual.width, 900)
    XCTAssertEqual(actual.height, 225)
  }
}

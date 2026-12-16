import AppKit
import QuanVerification
import XCTest

@testable import Quan

final class ArchiveTests: XCTestCase {
  // Exercise the real window/archive lifecycle with no shared Agent or image cache.
  // Only the two children use the archive and both run in a fresh verification scope.
  @MainActor func testPinSessionAcrossProcesses() throws {
    let env = ProcessInfo.processInfo.environment
    let key = "QUANPASTE_TEST_PIN_SESSION"
    let id = try XCTUnwrap(UUID(uuidString: env[key] ?? UUID().uuidString))
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("QuanPastePinTest-" + id.uuidString)
    let archive = PinArchive(directory: root.appendingPathComponent("pins"))
    let phase = env[key + "_PHASE"]
    if phase == nil {
      try FileManager.default.createDirectory(
        at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      defer { try? FileManager.default.removeItem(at: root) }
      for stage in ["save", "restore"] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = [
          "xctest", "-XCTest", "QuanTests.ArchiveTests/testPinSessionAcrossProcesses",
          Bundle(for: ArchiveTests.self).bundleURL.path,
        ]
        process.environment = env.merging([key: id.uuidString, key + "_PHASE": stage]) { _, new in
          new
        }
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationReason, .exit, stage)
        XCTAssertEqual(process.terminationStatus, 0, stage)
        let saved = try archive.load()
        XCTAssertEqual(saved.count, stage == "save" ? 2 : 0)
      }
      XCTAssertFalse(FileManager.default.fileExists(atPath: archive.directory.path))
      return
    }
    _ = NSApplication.shared
    _ = try XCTUnwrap(VerificationScope.current)
    let app = AppEnvironment.current.agent
    let manager = app.pinManager
    XCTAssertNil(manager.archive)
    XCTAssertTrue(manager.items.isEmpty)
    let screen = try XCTUnwrap(NSScreen.main).visibleFrame
    let origin = CGPoint(x: screen.minX + 40, y: screen.minY + 40)
    let resized = CGRect(origin: origin, size: CGSize(width: 198, height: 69))
    switch phase {
    case "save":
      manager.enableRestoration(true, archive: archive)
      let pin = app.pin(Pin.swatch(0x336699), at: origin, id: id)
      pin.card = 0x336699
      pin.groupName = "QA 8355"
      pin.transform.flip = true
      pin.transform.background = .checker
      pin.locked = true
      let window = try XCTUnwrap(pin.window)
      window.setFrame(resized, display: true)
      window.ignoresMouseEvents = true
      window.alphaValue = 0.65
      window.level = .normal
      window.collectionBehavior.remove(.canJoinAllSpaces)
      let outside = CGPoint(x: screen.maxX + 200, y: screen.maxY + 200)
      _ = app.pin(Pin.swatch(0x119944), at: outside, show: false)
      app.pin(Pin.swatch(0xAA0055)).closePin()
      // Terminate immediately, before the debounced save has run.
      Delegate().applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    case "restore":
      manager.enableRestoration(true, archive: archive, load: true)
      XCTAssertEqual(manager.items.count, 2)
      let pin = try XCTUnwrap(manager.items.first { $0.id == id })
      let window = try XCTUnwrap(pin.window)
      XCTAssertEqual(manager.items.filter { $0.window?.isVisible == true }.map(\.id), [id])
      XCTAssertEqual(window.frame, resized)
      let hidden = try XCTUnwrap(manager.items.first { $0.id != id }?.window)
      XCTAssertTrue(NSScreen.screens.contains { $0.visibleFrame.contains(hidden.frame) })
      XCTAssertEqual(window.alphaValue, 0.65, accuracy: 0.001)
      XCTAssertEqual(window.level, .normal)
      XCTAssertFalse(window.collectionBehavior.contains(.canJoinAllSpaces))
      XCTAssertTrue(pin.locked && window.ignoresMouseEvents)
      XCTAssertEqual(pin.groupName, "QA 8355")
      XCTAssertEqual(pin.card, 0x336699)
      XCTAssertTrue(pin.transform.flip)
      XCTAssertEqual(pin.transform.background, .checker)
      // Compare the exported sRGB bytes without NSColor's calibrated RGB conversion.
      let image = try XCTUnwrap(pin.pixels)
      let bitmap = try XCTUnwrap(RenderPipeline.bitmap(image.width, image.height))
      bitmap.draw(image, in: image.pixelBounds)
      let pixels = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
      XCTAssertEqual(Array(UnsafeBufferPointer(start: pixels, count: 4)), [51, 102, 153, 255])
      app.action(6)
      XCTAssertFalse(pin.locked || window.ignoresMouseEvents)
      pin.closePin()
      XCTAssertEqual(try archive.load().count, 1)
      manager.enableRestoration(false, archive: archive)
      manager.items.forEach { $0.closePin() }
    default: XCTFail("Unexpected pin session stage")
    }
  }

  @MainActor func testRestoreAndClear() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let archive = PinArchive(directory: url)
    defer { try? archive.clear() }
    let pb = NSPasteboard.withUniqueName()
    defer { pb.releaseGlobally() }
    pb.setString("#AABBCC", forType: .string)
    let pin = try XCTUnwrap(AppEnvironment.current.agent.pinInput(pb))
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
    let manager = AppEnvironment.current.agent.pinManager
    XCTAssertNil(manager.archive)
    manager.enableRestoration(true, archive: archive)
    defer { manager.enableRestoration(false, archive: archive) }
    let p = AppEnvironment.current.agent.pin(Pin.swatch(0xaabbcc))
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

  @MainActor func testPinPlacementFallbackWithoutScreens() {
    let imageSize = NSSize(width: 240, height: 120)
    let headless = Agent.pinPlacement(
      imageSize: imageSize, origin: nil, screenFrame: nil, visibleFrame: nil)
    XCTAssertEqual(headless, CGRect(origin: .zero, size: imageSize))

    let explicitOrigin = CGPoint(x: 120, y: 80)
    let positioned = Agent.pinPlacement(
      imageSize: imageSize, origin: explicitOrigin, screenFrame: nil, visibleFrame: nil)
    XCTAssertEqual(positioned, CGRect(origin: explicitOrigin, size: imageSize))

    let screenFrame = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let visibleFrame = CGRect(x: 0, y: 40, width: 1000, height: 700)
    let oversized = Agent.pinPlacement(
      imageSize: NSSize(width: 2000, height: 700), origin: nil,
      screenFrame: screenFrame, visibleFrame: visibleFrame)
    XCTAssertEqual(oversized.width, 1000, accuracy: 0.001)
    XCTAssertEqual(oversized.height, 350, accuracy: 0.001)
    XCTAssertEqual(oversized.midX, screenFrame.midX, accuracy: 0.001)
    XCTAssertEqual(oversized.midY, screenFrame.midY, accuracy: 0.001)

    let zeroSized = Agent.pinPlacement(
      imageSize: .zero, origin: nil, screenFrame: screenFrame, visibleFrame: visibleFrame)
    XCTAssertTrue(zeroSized.origin.x.isFinite && zeroSized.origin.y.isFinite)
    XCTAssertEqual(zeroSized.size, .zero)
  }
}

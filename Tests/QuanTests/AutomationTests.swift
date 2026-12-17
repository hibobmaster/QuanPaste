import AppKit
import Darwin
import XCTest

@testable import Quan

final class AutomationTests: XCTestCase {
  func testCommandSyntax() throws {
    let request = try CommandRequest.parse(["capture", "--scroll", "--output", "screen.png"])
    XCTAssertTrue(request.scroll)
    XCTAssertTrue(try XCTUnwrap(request.output).path.hasPrefix("/"))
    XCTAssertEqual(try CommandRequest.parse(["color", "--format", "RGB"]).format, "rgb")
    XCTAssertEqual(try CommandRequest.parse(["history", "--search", "长截图"]).query, "长截图")
    XCTAssertThrowsError(try CommandRequest.parse(["capture", "--output", "bad.jpg"]))
    XCTAssertThrowsError(try CommandRequest.parse(["capture", "--scroll", "--scroll"]))
    XCTAssertThrowsError(try CommandRequest.parse(["ocr", "--file"]))
    XCTAssertThrowsError(try CommandRequest.parse(["pin", "--format", "rgb"]))
    XCTAssertEqual(
      Set([CommandFailure.usage, .cancelled, .permission, .failed, .busy].map(\.rawValue)).count, 5)
  }
  func testSingleInstanceChannelAndUnicode() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(
      "qp" + String(UUID().uuidString.prefix(12)))
    defer { try? FileManager.default.removeItem(at: path) }
    let server = LocalChannel(root: path)
    let other = LocalChannel(root: path)
    try server.serve { request, reply in reply(request) }
    XCTAssertThrowsError(try other.serve { _, _ in }) { error in
      guard case LocalChannel.Failure.occupied = error else {
        XCTFail()
        return
      }
    }
    let data = Data(String(repeating: "长截图👍", count: 2000).utf8)
    XCTAssertEqual(try other.request(data), data)
    XCTAssertEqual(try other.request(Data("next".utf8)), Data("next".utf8))
    withExtendedLifetime(server) {}
  }
  @MainActor func testDeliveryCancelAndBusy() async throws {
    let instance = Agent()
    instance.busy = true
    var result: CommandReply?
    await instance.dispatch(CommandRequest(verb: .capture)) { result = $0 }
    XCTAssertEqual(result?.code, 5)
    var replies = [CommandReply]()
    instance.interactive = InteractiveRequest(CommandRequest(verb: .color)) { replies.append($0) }
    instance.end(preserveRequest: true)
    XCTAssertTrue(replies.isEmpty)
    instance.end()
    instance.end()
    XCTAssertEqual(replies.map(\.code), [3])
    let source = RenderPipeline.bitmap(85, 140)!.makeImage()!
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".png")
    defer { try? FileManager.default.removeItem(at: url) }
    instance.interactive = InteractiveRequest(CommandRequest(verb: .capture, output: url)) {
      replies.append($0)
    }
    try await instance.returnImage(source)
    XCTAssertEqual(replies.last?.value, url.path)
    XCTAssertEqual(try Codec.read(url).height, 140)
    instance.interactive = InteractiveRequest(CommandRequest(verb: .capture, output: url)) {
      replies.append($0)
    }
    do {
      try await instance.returnImage(source)
      XCTFail("Overwrote existing export")
    } catch {}
    instance.end()
  }
}

extension AutomationTests {
  @MainActor func testStoppingAnIntentOnlyCancelsItsOwnSession() {
    let instance = Agent()
    var codes = [Int32]()
    let first = InteractiveRequest(CommandRequest(verb: .ocr)) { codes.append($0.code) }
    let later = InteractiveRequest(CommandRequest(verb: .capture)) { codes.append($0.code) }
    instance.interactive = first
    instance.afterSelection = .ocr
    instance.busy = true
    let recognition = Task<Void, Never> { try? await Task.sleep(for: .seconds(5)) }
    instance.ocrTask = recognition
    instance.cancel(first)
    XCTAssertTrue(recognition.isCancelled)
    XCTAssertNil(instance.ocrTask)
    XCTAssertNil(instance.afterSelection)
    XCTAssertNil(instance.interactive)
    XCTAssertFalse(instance.busy)
    instance.interactive = later
    instance.cancel(first)
    XCTAssertTrue(instance.interactive === later)
    instance.complete(CommandReply("ok"))
    XCTAssertEqual(codes, [CommandFailure.cancelled.rawValue, 0])
  }

  @MainActor func testPrecancelledIntentDoesNotStartACapture() async {
    let job = Task { @MainActor in try await performQuanAction("capture") }
    job.cancel()
    do {
      _ = try await job.value
      XCTFail("A cancelled action must not start a new interaction")
    } catch {
      XCTAssertTrue(error is CancellationError)
    }
    let app = AppEnvironment.current.agent
    XCTAssertNil(app.interactive)
    XCTAssertTrue(app.panels.isEmpty)
  }

  @MainActor func testPermissionDeniedDoesNotStartAnInteractiveSession() async {
    let instance = Agent()
    for action in [CommandRequest.Verb.color, .ocr, .capture] {
      var result: CommandReply?
      await instance.dispatch(
        CommandRequest(verb: action), screenAccess: { false }, completion: { result = $0 })
      XCTAssertEqual(result?.code, CommandFailure.permission.rawValue)
      XCTAssertFalse(instance.busy)
      XCTAssertNil(instance.interactive)
      XCTAssertTrue(instance.panels.isEmpty)
    }
  }
  func testIsolatedCLIChannelNeverFallsBackToTheRegularApp() async throws {
    let id = UUID()
    let server = LocalChannel.verification(id)
    XCTAssertNotEqual(server.root, LocalChannel().root)
    defer { try? FileManager.default.removeItem(at: server.root) }
    try server.serve { payload, send in send(payload) }
    let bytes = Data("temporary".utf8)
    XCTAssertEqual(try LocalChannel.verification(id).request(bytes), bytes)
    XCTAssertThrowsError(try LocalChannel.verification(UUID()).request(bytes))
  }

  func testVersionFlagAndFormatting() async {
    XCTAssertEqual(
      CommandRequest.versionDescription(infoDictionary: [
        "CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "42",
      ]),
      "QuanPaste 1.2.3 (42)")
    XCTAssertEqual(
      CommandRequest.versionDescription(infoDictionary: ["CFBundleShortVersionString": "1.2.3"]),
      "QuanPaste 1.2.3")
    XCTAssertEqual(CommandRequest.versionDescription(infoDictionary: nil), "QuanPaste dev")
    XCTAssertTrue(CommandRequest.usage.contains("--version"))

    let isolated = LocalChannel.verification(UUID())
    let longExit = await runCommandLine(["--version"], channel: isolated, allowLaunch: false)
    XCTAssertEqual(longExit, 0)
    let shortExit = await runCommandLine(["-v"], channel: isolated, allowLaunch: false)
    XCTAssertEqual(shortExit, 0)
    let extraArgExit = await runCommandLine(
      ["--version", "extra"], channel: isolated, allowLaunch: false)
    XCTAssertEqual(extraArgExit, CommandFailure.usage.rawValue)
  }

  func testChannelHardensDirectoryPermissionsAndRejectsSymlink() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(
      "qpp-" + String(UUID().uuidString.prefix(8)))
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
    let server = LocalChannel(root: root)
    try server.serve { payload, reply in reply(payload) }

    var st = stat()
    XCTAssertEqual(stat(root.path, &st), 0)
    XCTAssertEqual(st.st_mode & 0o7777, 0o700)

    let target = fm.temporaryDirectory.appendingPathComponent(
      "qpt-" + String(UUID().uuidString.prefix(8)))
    let link = fm.temporaryDirectory.appendingPathComponent(
      "qpl-" + String(UUID().uuidString.prefix(8)))
    try fm.createDirectory(at: target, withIntermediateDirectories: true)
    try fm.createSymbolicLink(at: link, withDestinationURL: target)
    defer {
      try? fm.removeItem(at: link)
      try? fm.removeItem(at: target)
    }

    let symlinkChannel = LocalChannel(root: link)
    XCTAssertThrowsError(try symlinkChannel.reserve()) { error in
      guard case LocalChannel.Failure.invalid = error else {
        XCTFail("Expected LocalChannel.Failure.invalid, got \(error)")
        return
      }
    }
  }

  func testChannelAvoidsHeadOfLineBlockingOnStalledClient() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "qph-" + String(UUID().uuidString.prefix(8)))
    defer { try? FileManager.default.removeItem(at: root) }
    let server = LocalChannel(root: root)
    let client = LocalChannel(root: root)
    try server.serve { payload, reply in reply(payload) }

    let stalledFD = socket(AF_UNIX, SOCK_STREAM, 0)
    XCTAssertGreaterThanOrEqual(stalledFD, 0)
    defer { Darwin.close(stalledFD) }

    var addr = sockaddr_un()
    let sockPath = server.socketPath
    let pathBytes = Array(sockPath.utf8CString)
    XCTAssertLessThanOrEqual(pathBytes.count, MemoryLayout.size(ofValue: addr.sun_path))
    addr.sun_family = sa_family_t(AF_UNIX)
    let length = socklen_t(MemoryLayout.size(ofValue: addr))
    addr.sun_len = UInt8(length)
    withUnsafeMutableBytes(of: &addr.sun_path) { buffer in
      buffer.copyBytes(from: pathBytes.map { UInt8(bitPattern: $0) })
    }
    let connected = withUnsafePointer(to: &addr) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(stalledFD, $0, length)
      }
    }
    XCTAssertEqual(connected, 0)

    // Write partial bytes without SHUT_WR / EOF so the stalled client holds its receive call open.
    _ = "{".withCString { Darwin.write(stalledFD, $0, 1) }

    let start = ContinuousClock.now
    let fastPayload = Data("fast".utf8)
    XCTAssertEqual(try client.request(fastPayload), fastPayload)
    let elapsed = ContinuousClock.now - start
    XCTAssertLessThan(elapsed, .seconds(2))
    withExtendedLifetime(server) {}
  }

  func testLongRootReservesSingleInstanceLockEvenWhenSocketPathExceedsLimit() throws {
    let longSegment = String(repeating: "long-user-segment-", count: 8)
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("qp-long-" + UUID().uuidString)
      .appendingPathComponent(longSegment)
    defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }

    let first = LocalChannel(root: root)
    XCTAssertThrowsError(try first.serve { payload, reply in reply(payload) })
    XCTAssertTrue(first.hasReservedLock)

    let second = LocalChannel(root: root)
    XCTAssertThrowsError(try second.reserve()) { error in
      guard case LocalChannel.Failure.occupied = error else {
        return XCTFail("Expected occupied error, got \(error)")
      }
    }
    withExtendedLifetime(first) {}
  }

  #if QUAN_SANDBOX
    @MainActor func testStartChannelKeepsSingleInstanceLockOnOversizedSocketPathInSandbox() {
      let env = AppEnvironment.ephemeral()
      defer { env.cleanup() }
      let longSegment = String(repeating: "sandbox-long-path-", count: 8)
      let root = env.dataRoot.appendingPathComponent(longSegment)
      let primary = LocalChannel(root: root)
      XCTAssertTrue(startChannel(primary, environment: env))
      XCTAssertTrue(env.agent.channel === primary)

      let duplicate = LocalChannel(root: root)
      XCTAssertFalse(startChannel(duplicate, environment: AppEnvironment.ephemeral()))
      env.agent.channel = nil
    }
  #endif
}

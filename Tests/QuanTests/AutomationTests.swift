import AppKit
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
      await instance.dispatch(CommandRequest(verb: action), screenAccess: { false }) { result = $0 }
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
}

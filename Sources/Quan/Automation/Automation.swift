import AppKit
public import Foundation
import OSLog

package struct CommandRequest: Codable, Equatable, Sendable {
  package enum Verb: String, Codable, Sendable { case capture, pin, color, ocr, history, settings }
  package let verb: Verb
  package var file: URL?
  package var output: URL?
  package var format = "hex"
  package var scroll = false
  package var query = ""
  package static let usage = """
    QuanPaste capture [--scroll] [--output FILE.png]
    QuanPaste pin [--file IMAGE]
    QuanPaste color [--format hex|rgb|hsl]
    QuanPaste ocr [--file IMAGE]
    QuanPaste history [--search TEXT]
    QuanPaste --settings | --version | --help
    """
  package static func versionDescription(
    infoDictionary: [String: Any]? = Bundle.main.infoDictionary
  ) -> String {
    func normalized(_ raw: Any?) -> String? {
      guard let value = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
        !value.isEmpty
      else { return nil }
      return value
    }
    let version = normalized(infoDictionary?["CFBundleShortVersionString"]) ?? AboutMetadata.fallbackVersion
    if let build = normalized(infoDictionary?["CFBundleVersion"]) {
      return "QuanPaste \(version) (\(build))"
    }
    return "QuanPaste \(version)"
  }
  package static func parse(_ args: [String]) throws -> Self {
    guard let first = args.first,
      let verb = Verb(rawValue: first == "--settings" ? "settings" : first)
    else { throw CommandFailure.usage }
    var req = Self(verb: verb)
    var index = 1
    var seen = Set<String>()
    while index < args.count {
      let key = args[index]
      guard seen.insert(key).inserted else { throw CommandFailure.usage }
      index += 1
      if key == "--scroll", verb == .capture {
        req.scroll = true
        continue
      }
      guard index < args.count, !args[index].isEmpty else { throw CommandFailure.usage }
      let value = args[index]
      index += 1
      switch (verb, key) {
      case (.ocr, "--file"), (.pin, "--file"):
        req.file =
          URL(fileURLWithPath: (value as NSString).expandingTildeInPath).standardizedFileURL
      case (.capture, "--output"):
        req.output =
          URL(fileURLWithPath: (value as NSString).expandingTildeInPath).standardizedFileURL
        guard req.output?.pathExtension.lowercased() == "png" else { throw CommandFailure.usage }
      case (.color, "--format"):
        guard ["hex", "rgb", "hsl"].contains(value.lowercased()) else { throw CommandFailure.usage }
        req.format = value.lowercased()
      case (.history, "--search"): req.query = value
      default: throw CommandFailure.usage
      }
    }
    return req
  }
}
package enum CommandFailure: Int32, Error, LocalizedError, Sendable {
  case failed = 1
  case usage = 2
  case cancelled = 3
  case permission = 4
  case busy = 5
  package var errorDescription: String? {
    switch self {
    case .failed: return tr("automation.operation_failed")
    case .usage: return CommandRequest.usage
    case .cancelled: return tr("automation.cancelled")
    case .permission: return tr("automation.screen_recording_permission_required")
    case .busy: return tr("automation.another_capture_is_active")
    }
  }
}
struct CommandReply: Codable, Sendable {
  let code: Int32
  let value: String
  init(_ value: String) {
    self.value = value
    code = 0
  }
  init(error: any Error) {
    code = (error as? CommandFailure)?.rawValue ?? CommandFailure.failed.rawValue
    value = error.localizedDescription
  }
}

@MainActor package final class InteractiveRequest {
  package let request: CommandRequest
  let completion: (CommandReply) -> Void
  init(_ request: CommandRequest, completion: @escaping (CommandReply) -> Void) {
    self.request = request
    self.completion = completion
  }
}

extension Agent {
  func complete(_ reply: CommandReply) {
    let current = interactive
    interactive = nil
    current?.completion(reply)
  }
  @MainActor func dispatch(
    _ request: CommandRequest, screenAccess: () -> Bool = { CGPreflightScreenCaptureAccess() },
    completion: @escaping (CommandReply) -> Void
  ) async {
    await dispatch(InteractiveRequest(request, completion: completion), screenAccess: screenAccess)
  }
  @MainActor func dispatch(
    _ pending: InteractiveRequest, screenAccess: () -> Bool = { CGPreflightScreenCaptureAccess() }
  ) async {
    let request = pending.request
    let completion = pending.completion
    Log.ipc.debug("Dispatching command verb=\(request.verb.rawValue, privacy: .public)")
    if request.verb == .ocr, let file = request.file {
      do {
        guard file.isFileURL else { throw CommandFailure.usage }
        let image = try await Task.detached { try Codec.read(file) }.value
        completion(CommandReply(try await RecognitionService.shared.recognize(image).text))
      } catch {
        Log.ipc.error("File OCR command failed: \(error.localizedDescription, privacy: .public)")
        completion(CommandReply(error: error))
      }
      return
    }
    guard interactive == nil, !busy, panels.isEmpty else {
      completion(CommandReply(error: CommandFailure.busy))
      return
    }
    switch request.verb {
    case .settings:
      windowsUI.open(false)
      completion(CommandReply(""))
    case .history:
      openSearch(request.query)
      completion(CommandReply(""))
    case .pin:
      if let file = request.file {
        do {
          guard file.isFileURL else { throw CommandFailure.usage }
          let img = try Codec.read(file)
          let p = pin(NSImage(cgImage: img, size: .zero))
          completion(CommandReply(p.id.uuidString))
        } catch {
          Log.ipc.error("File pin command failed: \(error.localizedDescription, privacy: .public)")
          completion(CommandReply(error: error))
        }
      } else if let p = pinInput(environment.pasteboard) {
        completion(CommandReply(p.id.uuidString))
      } else {
        completion(CommandReply(error: CommandFailure.failed))
      }
    case .color, .capture, .ocr:
      guard screenAccess() else {
        completion(CommandReply(error: CommandFailure.permission))
        return
      }
      interactive = pending
      if request.scroll { afterSelection = .scroll }
      if request.verb == .ocr { afterSelection = .ocr }
      busy = true
      await capture(request.verb == .color)
      if panels.isEmpty, interactive === pending {
        complete(CommandReply(error: CommandFailure.failed))
      }
    }
  }

  @MainActor func cancel(_ pending: InteractiveRequest) {
    guard interactive === pending else { return }
    scrolling?.close(preserveRequest: true)
    end()
  }

  @MainActor func returnImage(_ image: CGImage) async throws {
    try Task.checkCancellation()
    guard let current = interactive else { throw CancellationError() }
    let request = current.request
    if request.verb == .ocr {
      let text = try await RecognitionService.shared.recognize(image).text
      try Task.checkCancellation()
      guard interactive === current else { throw CancellationError() }
      complete(CommandReply(text))
      return
    }
    guard request.verb == .capture else { throw CommandFailure.usage }
    var exportConfig = Export(environment: environment, format: "PNG")
    #if QUAN_SANDBOX
      if request.output == nil,
        !exportConfig.authorizeIfNeeded(preferences: environment.preferences)
      {
        throw CommandFailure.cancelled
      }
    #endif
    let resolvedConfig = exportConfig
    let file = try await Task.detached {
      if let url = request.output {
        guard url.isFileURL, url.pathExtension.lowercased() == "png" else {
          throw CommandFailure.usage
        }
        try FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Codec.encode(image, resolvedConfig).write(to: url, options: .withoutOverwriting)
        return url
      }
      return try Codec.save(image, resolvedConfig)
    }.value
    guard interactive === current else { throw CancellationError() }
    complete(CommandReply(file.path))
  }
}

@MainActor public func performQuanAction(_ name: String, file: URL? = nil) async throws -> String {
  try await performQuanAction(name, file: file, environment: .current)
}

@MainActor package func performQuanAction(
  _ name: String, file: URL? = nil, environment: AppEnvironment
) async throws -> String {
  let agent = environment.agent
  guard let verb = CommandRequest.Verb(rawValue: name) else { throw CommandFailure.usage }
  var req = CommandRequest(verb: verb, file: file)
  if verb == .capture, req.output == nil {
    try FileManager.default.createDirectory(
      at: environment.transfersDirectory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    req.output = environment.transfersDirectory.appendingPathComponent(
      "QuanPaste-" + UUID().uuidString + ".png")
  }
  try Task.checkCancellation()
  // Wait in the intent task itself. Cancelling a suspended AsyncStream
  // iterator wakes it, unlike a detached request waiting on a continuation.
  let (replies, sender) = AsyncStream<CommandReply>.makeStream()
  let pending = InteractiveRequest(req) { reply in
    sender.yield(reply)
    sender.finish()
  }
  defer {
    sender.finish()
    agent.cancel(pending)
  }
  await agent.dispatch(pending)
  for await reply in replies {
    try Task.checkCancellation()
    if reply.code != 0 { throw CommandFailure(rawValue: reply.code) ?? .failed }
    return reply.value
  }
  throw CancellationError()
}

@MainActor package func startChannel(
  _ server: LocalChannel = LocalChannel(), environment: AppEnvironment = .current
) -> Bool {
  let agent = environment.agent
  do {
    try server.serve { bytes, send in
      Task { @MainActor in
        let reply: (CommandReply) -> Void = { send((try? JSONEncoder().encode($0)) ?? Data()) }
        do {
          try await agent.dispatch(
            JSONDecoder().decode(CommandRequest.self, from: bytes), completion: reply)
        } catch { reply(CommandReply(error: CommandFailure.usage)) }
      }
    }
    agent.channel = server
    return true
  } catch LocalChannel.Failure.occupied {
    Log.ipc.info("Another QuanPaste instance already owns the IPC channel")
    return false
  } catch {
    #if QUAN_SANDBOX
      if server.hasReservedLock {
        Log.ipc.warning(
          "Proceeding with single-instance lock without local IPC socket: \(error.localizedDescription, privacy: .public)"
        )
        agent.channel = server
        return true
      }
    #endif
    Log.ipc.error("QuanPaste IPC unavailable: \(error.localizedDescription, privacy: .public)")
    FileHandle.standardError.write(Data("QuanPaste IPC unavailable\n".utf8))
    // Do not open the database or register hotkeys without single-instance ownership.
    return false
  }
}

public func runCommandLine(_ arguments: [String]) async -> Int32 {
  await runCommandLine(arguments, channel: LocalChannel(), allowLaunch: true)
}

package func runCommandLine(_ arguments: [String], channel: LocalChannel, allowLaunch: Bool) async
  -> Int32
{
  let args = arguments
  if args == ["--help"] || args == ["-h"] {
    print(CommandRequest.usage)
    return 0
  }
  if args == ["--version"] || args == ["-v"] {
    FileHandle.standardOutput.write(Data((CommandRequest.versionDescription() + "\n").utf8))
    return 0
  }
  let reply: CommandReply
  do {
    let request = try CommandRequest.parse(args)
    let bytes = try JSONEncoder().encode(request)
    let response = try await Task.detached { () throws -> Data in
      do { return try channel.request(bytes) } catch LocalChannel.Failure.unavailable {
        if request.verb == .ocr, let file = request.file {
          let result = try await RecognitionService.shared.recognize(Codec.read(file))
          return try JSONEncoder().encode(CommandReply(result.text))
        }
        guard allowLaunch, Bundle.main.bundleURL.pathExtension == "app" else {
          throw CommandFailure.failed
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.createsNewApplicationInstance = true
        try await withCheckedThrowingContinuation {
          (continuation: CheckedContinuation<Void, any Error>) in
          NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) {
            _, error in
            if let error { continuation.resume(throwing: error) } else { continuation.resume() }
          }
        }
        for _ in 0..<80 {
          do { return try channel.request(bytes) } catch LocalChannel.Failure.unavailable {
            try await Task.sleep(for: .milliseconds(100))
          }
        }
        throw CommandFailure.failed
      }
    }.value
    reply = try JSONDecoder().decode(CommandReply.self, from: response)
  } catch { reply = CommandReply(error: error) }
  if !reply.value.isEmpty {
    let out = reply.code == 0 ? FileHandle.standardOutput : FileHandle.standardError
    out.write(Data((reply.value + "\n").utf8))
  }
  return reply.code
}

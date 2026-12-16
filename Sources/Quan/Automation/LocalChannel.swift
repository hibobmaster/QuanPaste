import Darwin
package import Foundation
import os

/// One login user, one menu-bar owner. The UNIX socket carries one JSON
/// request and one response per connection. EOF delimits each direction.
package final class LocalChannel: @unchecked Sendable {
  package enum Failure: Error { case unavailable, invalid, occupied }
  package let root: URL
  package static func verification(_ id: UUID) -> LocalChannel {
    LocalChannel(
      root: FileManager.default.temporaryDirectory.appendingPathComponent(
        "qp-" + id.uuidString.prefix(12)))
  }
  private let lock = OSAllocatedUnfairLock()
  private var owner: Int32 = -1
  private var listener: (any DispatchSourceRead)?
  private let queue = DispatchQueue(label: "QuanPaste.automation", qos: .userInitiated)
  private var endpoint: String { root.appendingPathComponent("command.sock").path }
  package init(
    root: URL = FileManager.default.temporaryDirectory.appendingPathComponent(
      "com.bobmaster.quanpaste")
  ) {
    self.root = root
  }
  private func socketFD() throws -> Int32 {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw Failure.unavailable }
    preventPipeSignal(fd)
    return fd
  }
  private func preventPipeSignal(_ fd: Int32) {
    var flag: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &flag, socklen_t(MemoryLayout.size(ofValue: flag)))
  }
  private func address(_ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) throws -> Int32 {
    var a = sockaddr_un()
    let bytes = Array(endpoint.utf8CString)
    guard bytes.count <= MemoryLayout.size(ofValue: a.sun_path) else { throw Failure.invalid }
    a.sun_family = sa_family_t(AF_UNIX)
    let length = socklen_t(MemoryLayout.size(ofValue: a))
    a.sun_len = UInt8(length)
    withUnsafeMutableBytes(of: &a.sun_path) { buffer in
      buffer.copyBytes(from: bytes.map { UInt8(bitPattern: $0) })
    }
    return withUnsafePointer(to: &a) { p in
      p.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, length) }
    }
  }
  private func permitted(_ fd: Int32) -> Bool {
    var user: uid_t = 0
    var group: gid_t = 0
    return getpeereid(fd, &user, &group) == 0 && user == geteuid()
  }
  private func sendData(_ data: Data, to fd: Int32) throws {
    try data.withUnsafeBytes { bytes in
      var index = 0
      while index < bytes.count {
        let sent = Darwin.write(fd, bytes.baseAddress!.advanced(by: index), bytes.count - index)
        if sent < 0 && errno == EINTR { continue }
        guard sent > 0 else { throw Failure.invalid }
        index += sent
      }
    }
    shutdown(fd, SHUT_WR)
  }
  private func receive(_ fd: Int32, limit: Int) throws -> Data {
    var bytes = [UInt8](repeating: 0, count: 8192)
    var result = Data()
    while true {
      let n = Darwin.read(fd, &bytes, bytes.count)
      if n < 0 && errno == EINTR { continue }
      guard n >= 0, result.count + n <= limit else { throw Failure.invalid }
      if n == 0 { return result }
      result.append(contentsOf: bytes.prefix(n))
    }
  }
  func request(_ data: Data) throws -> Data {
    let fd = try socketFD()
    defer { Darwin.close(fd) }
    guard try address({ connect(fd, $0, $1) }) == 0 else { throw Failure.unavailable }
    guard permitted(fd) else { throw Failure.invalid }
    try sendData(data, to: fd)
    let received = try receive(fd, limit: 32 * 1024 * 1024)
    guard !received.isEmpty else { throw Failure.invalid }
    return received
  }
  // An interactive test must exclude normal instances without serving normal
  // commands. Reserve only the lock, never unlink or bind the real socket.
  package func reserve() throws {
    guard lock.withLock({ owner < 0 }) else { throw Failure.occupied }
    let fm = FileManager.default
    try fm.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let lockPath = root.appendingPathComponent("owner").path
    let fd = open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard fd >= 0 else { throw Failure.unavailable }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
      Darwin.close(fd)
      throw Failure.occupied
    }
    let stored = lock.withLock { () -> Bool in
      guard owner < 0 else { return false }
      owner = fd
      return true
    }
    if !stored {
      Darwin.close(fd)
      throw Failure.occupied
    }
  }
  package func serve(
    _ action: @escaping @Sendable (Data, @escaping @Sendable (Data) -> Void) -> Void
  ) throws {
    try reserve()
    unlink(endpoint)
    let server = try socketFD()
    var listening = false
    defer { if !listening { Darwin.close(server) } }
    guard try address({ Darwin.bind(server, $0, $1) }) == 0, listen(server, 8) == 0 else {
      throw Failure.unavailable
    }
    _ = fcntl(server, F_SETFL, O_NONBLOCK)
    let source = DispatchSource.makeReadSource(fileDescriptor: server, queue: queue)
    source.setCancelHandler { Darwin.close(server) }
    source.setEventHandler { [weak self] in
      guard let self else { return }
      let client = accept(server, nil, nil)
      guard client >= 0 else { return }
      guard permitted(client) else {
        Darwin.close(client)
        return
      }
      _ = fcntl(client, F_SETFL, 0)
      preventPipeSignal(client)
      var timeout = timeval(tv_sec: 5, tv_usec: 0)
      setsockopt(
        client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout)))
      setsockopt(
        client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout)))
      do {
        let payload = try receive(client, limit: 64 * 1024)
        action(payload) { response in
          self.queue.async {
            defer { Darwin.close(client) }
            try? self.sendData(response, to: client)
          }
        }
      } catch { Darwin.close(client) }
    }
    lock.withLock { listener = source }
    source.resume()
    listening = true
  }
  deinit {
    let (currentOwner, currentListener) = lock.withLock { () -> (Int32, (any DispatchSourceRead)?) in
      let state = (owner, listener)
      owner = -1
      listener = nil
      return state
    }
    currentListener?.cancel()
    if currentOwner >= 0 {
      if currentListener != nil { unlink(endpoint) }
      Darwin.close(currentOwner)
    }
  }
}

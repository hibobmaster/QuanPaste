import Darwin
package import Foundation
import OSLog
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
  private static let maxConcurrentClients = 32
  private final class ClientConnection: @unchecked Sendable {
    private let fdLock: OSAllocatedUnfairLock<Int32>
    private let onClose: @Sendable () -> Void

    init(fd: Int32, onClose: @escaping @Sendable () -> Void) {
      self.fdLock = OSAllocatedUnfairLock(initialState: fd)
      self.onClose = onClose
    }

    func finish(_ body: (Int32) -> Void) {
      let fd = fdLock.withLock { current -> Int32 in
        let value = current
        current = -1
        return value
      }
      guard fd >= 0 else { return }
      defer {
        Darwin.close(fd)
        onClose()
      }
      body(fd)
    }

    func close() {
      finish { _ in }
    }

    deinit {
      close()
    }
  }

  private let lock = OSAllocatedUnfairLock()
  private var owner: Int32 = -1
  private var activeClients = 0
  private var listener: (any DispatchSourceRead)?
  private let queue = DispatchQueue(label: "QuanPaste.automation", qos: .userInitiated)
  private let clientQueue = DispatchQueue(
    label: "QuanPaste.automation.client", qos: .userInitiated, attributes: .concurrent)
  package var hasReservedLock: Bool { lock.withLock { owner >= 0 } }
  #if QUAN_SANDBOX
    package static let socketFilename = "s"
  #else
    package static let socketFilename = "command.sock"
  #endif
  package var socketPath: String { root.appendingPathComponent(Self.socketFilename).path }
  private var endpoint: String { socketPath }
  package static var defaultRoot: URL {
    #if QUAN_SANDBOX
      // The container already isolates the app. Resolve symlinks and keep
      // names compact so long usernames stay within sockaddr_un.sun_path.
      FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        .appendingPathComponent("q")
    #else
      FileManager.default.temporaryDirectory.appendingPathComponent(AppIdentity.bundleIdentifier)
    #endif
  }

  package init(root: URL = LocalChannel.defaultRoot) {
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
      guard let base = bytes.baseAddress else { return }
      var index = 0
      while index < bytes.count {
        let sent = Darwin.write(fd, base.advanced(by: index), bytes.count - index)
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
    var existing = stat()
    if lstat(root.path, &existing) == 0 {
      guard (existing.st_mode & S_IFMT) == S_IFDIR else {
        Log.ipc.error("IPC directory path is not a regular directory (mode=\(existing.st_mode, privacy: .public))")
        throw Failure.invalid
      }
    } else {
      try fm.createDirectory(
        at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    let dirFD = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard dirFD >= 0 else {
      let err = errno
      Log.ipc.error("Failed to open IPC directory safely (errno=\(err, privacy: .public))")
      throw (err == ELOOP || err == ENOTDIR) ? Failure.invalid : Failure.unavailable
    }
    defer { Darwin.close(dirFD) }

    var st = stat()
    guard fstat(dirFD, &st) == 0 else {
      Log.ipc.error("Failed to stat IPC directory (errno=\(errno, privacy: .public))")
      throw Failure.unavailable
    }
    guard (st.st_mode & S_IFMT) == S_IFDIR, st.st_uid == geteuid() else {
      Log.ipc.error("IPC directory failed ownership or type validation (uid=\(st.st_uid, privacy: .public))")
      throw Failure.invalid
    }
    let perms = st.st_mode & 0o7777
    if perms != 0o700 {
      Log.ipc.warning("Tightening IPC directory permissions from \(perms, privacy: .public) to 0700")
      guard fchmod(dirFD, 0o700) == 0 else {
        Log.ipc.error("Failed to chmod IPC directory to 0700 (errno=\(errno, privacy: .public))")
        throw Failure.unavailable
      }
    }

    let fd = openat(dirFD, "owner", O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard fd >= 0 else {
      let err = errno
      Log.ipc.error("Failed to open IPC owner lock file (errno=\(err, privacy: .public))")
      throw err == ELOOP ? Failure.invalid : Failure.unavailable
    }
    var ownerStat = stat()
    guard fstat(fd, &ownerStat) == 0,
      (ownerStat.st_mode & S_IFMT) == S_IFREG,
      ownerStat.st_uid == geteuid()
    else {
      Log.ipc.error("IPC owner lock file failed ownership or type validation")
      Darwin.close(fd)
      throw Failure.invalid
    }
    if (ownerStat.st_mode & 0o7777) != 0o600, fchmod(fd, 0o600) != 0 {
      Log.ipc.error("Failed to chmod IPC owner lock file to 0600 (errno=\(errno, privacy: .public))")
      Darwin.close(fd)
      throw Failure.unavailable
    }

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
    guard try address({ Darwin.bind(server, $0, $1) }) == 0 else {
      Log.ipc.error("Failed to bind IPC socket (errno=\(errno, privacy: .public))")
      throw Failure.unavailable
    }
    chmod(endpoint, 0o600)
    guard listen(server, 8) == 0 else {
      Log.ipc.error("Failed to listen on IPC socket (errno=\(errno, privacy: .public))")
      throw Failure.unavailable
    }
    _ = fcntl(server, F_SETFL, O_NONBLOCK)
    let source = DispatchSource.makeReadSource(fileDescriptor: server, queue: queue)
    source.setCancelHandler { Darwin.close(server) }
    source.setEventHandler { [weak self] in
      guard let self else { return }
      while true {
        let client = accept(server, nil, nil)
        guard client >= 0 else { break }
        guard self.permitted(client) else {
          Log.ipc.warning("Rejected IPC client from unauthorized peer UID")
          Darwin.close(client)
          continue
        }
        let admitted = self.lock.withLock { () -> Bool in
          guard self.activeClients < Self.maxConcurrentClients else { return false }
          self.activeClients += 1
          return true
        }
        guard admitted else {
          Log.ipc.warning(
            "Rejected IPC client: max concurrent connections (\(Self.maxConcurrentClients, privacy: .public)) reached")
          Darwin.close(client)
          continue
        }
        _ = fcntl(client, F_SETFL, 0)
        self.preventPipeSignal(client)
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(
          client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout)))
        setsockopt(
          client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout)))
        let connection = ClientConnection(fd: client) { [weak self] in
          guard let self else { return }
          self.lock.withLock { self.activeClients -= 1 }
        }
        self.clientQueue.async { [weak self] in
          guard let self else {
            connection.close()
            return
          }
          do {
            let payload = try self.receive(client, limit: 64 * 1024)
            action(payload) { [weak self] response in
              guard let self else {
                connection.close()
                return
              }
              self.clientQueue.async {
                connection.finish { fd in
                  do {
                    try self.sendData(response, to: fd)
                  } catch {
                    Log.ipc.debug("Failed sending IPC response: \(error.localizedDescription, privacy: .public)")
                  }
                }
              }
            }
          } catch {
            Log.ipc.debug("Failed reading IPC request: \(error.localizedDescription, privacy: .public)")
            connection.close()
          }
        }
      }
    }
    lock.withLock { listener = source }
    source.resume()
    listening = true
    Log.ipc.info("Local IPC server listening")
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

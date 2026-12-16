package import AppKit
package import Foundation
package import Quan
import os

/// Launch argument parser for the verification executable (`QuanVerify`) and verification tests.
package struct VerificationLaunchArguments: Sendable {
  package enum Mode: Sendable, Equatable {
    case application, command, smoke, fixture, ui, workflow, verificationCommand
  }
  package static let current = Self(Array(CommandLine.arguments.dropFirst()))
  package let mode: Mode
  package let values: [String]
  package var isolated: Bool { mode != .application && mode != .command }

  package init(_ arguments: [String]) {
    func isDefault(_ flag: String) -> Bool {
      flag.hasPrefix("-Apple") || flag.hasPrefix("-NS")
    }
    var args = arguments[...]
    while let first = args.first {
      if first.hasPrefix("-psn_") {
        args = args.dropFirst()
      } else if isDefault(first) {
        args = args.dropFirst()
        if let value = args.first, !value.hasPrefix("--"), !value.hasPrefix("-psn_"),
          !isDefault(value)
        {
          args = args.dropFirst()
        }
      } else {
        break
      }
    }
    values = Array(args)
    switch args.first {
    case "--test": mode = .smoke
    case "--scroll-fixture": mode = .fixture
    case "--verify-command": mode = .verificationCommand
    case "--verify-workflow": mode = .workflow
    case "--verify-ui": mode = .ui
    case "--measure" where args.contains("--verify-ui"): mode = .ui
    case "--measure" where args.dropFirst().allSatisfy({ $0 == "--settings" }):
      mode = .application
    case nil: mode = .application
    default: mode = .command
    }
  }
}

/// Signed smoke/UI checks use disposable storage and pasteboards.
/// Never run their migrations, exports or paste operations on user data.
package final class VerificationScope: @unchecked Sendable {
  private static let storage = OSAllocatedUnfairLock<VerificationScope?>(initialState: nil)

  @discardableResult package static func installScope() -> VerificationScope {
    let scope = VerificationScope()
    storage.withLock { $0 = scope }
    AppEnvironment.configure(scope.environment)
    atexit { VerificationScope.current?.cleanup() }
    return scope
  }

  package static var current: VerificationScope? {
    storage.withLock { installedScope in
      if let installedScope { return installedScope }
      let env = AppEnvironment.current
      guard env.isEphemeral || VerificationLaunchArguments.current.isolated else { return nil }
      let scope = VerificationScope(environment: env)
      installedScope = scope
      if !env.isEphemeral {
        atexit { VerificationScope.current?.cleanup() }
      }
      return scope
    }
  }

  @MainActor package static var isIsolated: Bool {
    guard let scope = current else { return false }
    return AppEnvironment.current === scope.environment
      && scope.environment.dataRoot == scope.root
      && scope.environment.preferences === scope.preferences
      && scope.environment.pasteboard.name != .general
  }

  package let session = UUID()
  package var interactiveChannel: LocalChannel { .verification(session) }
  private let lock = OSAllocatedUnfairLock()
  private var reservation: LocalChannel?
  package let environment: AppEnvironment
  package var preferences: UserDefaults { environment.preferences }
  package var root: URL { environment.dataRoot }

  package init() {
    self.environment = AppEnvironment.ephemeral(prefix: "QuanPasteVerification")
  }

  private init(environment: AppEnvironment) {
    self.environment = environment
  }

  private func synchronized<T>(_ body: () -> T) -> T {
    lock.lock()
    defer { lock.unlock() }
    return body()
  }

  package func pasteboard() -> NSPasteboard {
    environment.pasteboard
  }

  @MainActor package func beginInteractive(reserving channel: LocalChannel) -> Bool {
    guard synchronized({ reservation == nil }),
      (try? channel.reserve()) != nil,
      startChannel(interactiveChannel)
    else { return false }
    synchronized { reservation = channel }
    return true
  }

  package func cleanup() {
    let reserved = synchronized { () -> LocalChannel? in
      let state = reservation
      reservation = nil
      return state
    }
    if reserved != nil {
      try? FileManager.default.removeItem(at: interactiveChannel.root)
    }
    environment.cleanup()
  }
}

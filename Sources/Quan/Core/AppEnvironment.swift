package import AppKit
package import Foundation
import os

package final class AppEnvironment: @unchecked Sendable {
  package let preferences: UserDefaults
  package let dataRoot: URL
  package let picturesPath: String
  package let transfersDirectory: URL
  package let store: Store
  package let pinArchive: PinArchive
  package let isEphemeral: Bool

  private let suiteName: String?
  private let pasteboardFactory: @Sendable () -> NSPasteboard
  private let lock = OSAllocatedUnfairLock()
  private var cachedPasteboard: NSPasteboard?
  private var cleanedUp = false

  @MainActor private var cachedHistoryIndex: HistoryIndex?
  @MainActor private var cachedAgent: Agent?

  private struct GlobalState: @unchecked Sendable {
    var configured: AppEnvironment?
    var fallback: AppEnvironment?
  }
  private static let storage = OSAllocatedUnfairLock(initialState: GlobalState())

  package init(
    preferences: UserDefaults,
    dataRoot: URL,
    picturesPath: String,
    transfersDirectory: URL,
    suiteName: String? = nil,
    isEphemeral: Bool = false,
    pasteboardFactory: @escaping @Sendable () -> NSPasteboard
  ) {
    self.preferences = preferences
    self.dataRoot = dataRoot
    self.picturesPath = picturesPath
    self.transfersDirectory = transfersDirectory
    self.suiteName = suiteName
    self.isEphemeral = isEphemeral
    self.pasteboardFactory = pasteboardFactory
    self.store = Store(dataRoot)
    self.pinArchive = PinArchive(directory: dataRoot.appendingPathComponent("pins"))
  }

  package static func live() -> AppEnvironment {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("QuanPaste")
    let pics = NSHomeDirectory() + "/Pictures/QuanPaste"
    let transfers = FileManager.default.temporaryDirectory.appendingPathComponent(
      "QuanPaste-Transfers", isDirectory: true)
    return AppEnvironment(
      preferences: .standard,
      dataRoot: support,
      picturesPath: pics,
      transfersDirectory: transfers,
      suiteName: nil,
      isEphemeral: false,
      pasteboardFactory: { NSPasteboard.general }
    )
  }

  package static func ephemeral(prefix: String = "QuanPasteTest") -> AppEnvironment {
    let suite = "\(prefix)-\(UUID().uuidString)"
    let prefs = UserDefaults(suiteName: suite)!
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      suite, isDirectory: true)
    let pics = root.appendingPathComponent("exports").path
    let transfers = root.appendingPathComponent("QuanPaste-Transfers", isDirectory: true)
    return AppEnvironment(
      preferences: prefs,
      dataRoot: root,
      picturesPath: pics,
      transfersDirectory: transfers,
      suiteName: suite,
      isEphemeral: true,
      pasteboardFactory: { NSPasteboard.withUniqueName() }
    )
  }

  package static func configure(_ environment: AppEnvironment) {
    storage.withLock { state in
      state.configured = environment
    }
  }

  package static var current: AppEnvironment {
    storage.withLock { state in
      if let configured = state.configured { return configured }
      if let fallback = state.fallback { return fallback }
      let resolved: AppEnvironment
      #if DEBUG
        let testing =
          ProcessInfo.processInfo.processName == "xctest"
          || NSClassFromString("XCTestCase") != nil
          || Bundle.allBundles.contains { $0.bundleURL.pathExtension == "xctest" }
        if testing {
          resolved = .ephemeral(prefix: "QuanPasteTest")
          atexit { AppEnvironment.cleanupDefaultIfEphemeral() }
        } else {
          resolved = .live()
        }
      #else
        resolved = .live()
      #endif
      state.fallback = resolved
      return resolved
    }
  }

  private static func cleanupDefaultIfEphemeral() {
    let env = storage.withLock { $0.fallback }
    env?.cleanup()
  }

  private func synchronized<T>(_ body: () -> T) -> T {
    lock.lock()
    defer { lock.unlock() }
    return body()
  }

  package var pasteboard: NSPasteboard {
    if let existing = synchronized({ cachedPasteboard }) { return existing }
    let created = pasteboardFactory()
    let stored = synchronized { () -> NSPasteboard in
      if let existing = cachedPasteboard { return existing }
      cachedPasteboard = created
      return created
    }
    if isEphemeral && stored !== created {
      created.releaseGlobally()
    }
    return stored
  }

  @MainActor package var historyIndex: HistoryIndex {
    if let existing = cachedHistoryIndex { return existing }
    let created = HistoryIndex(store: store)
    cachedHistoryIndex = created
    return created
  }

  @MainActor package var agent: Agent {
    if let existing = cachedAgent { return existing }
    let created = Agent(environment: self)
    cachedAgent = created
    return created
  }

  package func cleanup() {
    let pb: NSPasteboard? = synchronized {
      guard isEphemeral, !cleanedUp else { return nil }
      cleanedUp = true
      let board = cachedPasteboard
      cachedPasteboard = nil
      return board
    }
    guard isEphemeral else { return }
    pb?.releaseGlobally()
    if let suiteName {
      preferences.removePersistentDomain(forName: suiteName)
    }
    try? FileManager.default.removeItem(at: dataRoot)
  }
}

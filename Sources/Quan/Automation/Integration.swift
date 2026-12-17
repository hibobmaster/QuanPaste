import AppKit
package import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Only accept composited pixels. Never put a document or a history URL on the pasteboard.
package struct ImageTransfer {
  let url: URL
  let png: Data
  init(_ image: CGImage, in root: URL = AppEnvironment.current.transfersDirectory) throws {
    let fm = FileManager.default
    try fm.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    url = root.appendingPathComponent("QuanPaste-" + UUID().uuidString + ".png")
    png = try Codec.encode(image, Export(format: "PNG"))
    try png.write(to: url, options: .withoutOverwriting)
  }
  package static func purge(
    in root: URL = AppEnvironment.current.transfersDirectory, now: Date = Date()
  ) {
    let fm = FileManager.default
    guard
      let files = try? fm.contentsOfDirectory(
        at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])
    else { return }
    for file in files
    where file.pathExtension == "png" && file.lastPathComponent.hasPrefix("QuanPaste-") {
      guard
        let values = try? file.resourceValues(forKeys: [
          .contentModificationDateKey, .isRegularFileKey,
        ]),
        values.isRegularFile == true, let date = values.contentModificationDate,
        now.timeIntervalSince(date) > 86400
      else { continue }
      try? fm.removeItem(at: file)
    }
  }
  @MainActor func write(_ pb: NSPasteboard) throws {
    let item = NSPasteboardItem()
    guard item.setData(png, forType: .png), item.setString(url.absoluteString, forType: .fileURL)
    else { throw CocoaError(.fileWriteUnknown) }
    pb.clearContents()
    guard pb.writeObjects([item]) else { throw CocoaError(.fileWriteUnknown) }
  }
  @MainActor static func copy(
    _ image: CGImage, size: CGSize = .zero, withFile: Bool = false,
    preferences: UserDefaults = AppEnvironment.current.preferences,
    directory: URL = AppEnvironment.current.transfersDirectory,
    to pb: NSPasteboard = AppEnvironment.current.pasteboard
  ) async throws {
    if withFile || preferences.bool(forKey: "copyWithFile") {
      let file = try await Task.detached { try ImageTransfer(image, in: directory) }.value
      do {
        try Task.checkCancellation()
        try file.write(pb)
      } catch {
        try? FileManager.default.removeItem(at: file.url)
        throw error
      }
    } else {
      pb.clearContents()
      guard pb.writeObjects([NSImage(cgImage: image, size: size)]) else {
        throw CocoaError(.fileWriteUnknown)
      }
    }
  }

  #if QUAN_SANDBOX
    package static func rememberExternalApp(_ url: URL, preferences: UserDefaults) {
      if let data = try? url.bookmarkData(options: .withSecurityScope) {
        preferences.set(data, forKey: "externalAppBookmark")
      } else {
        preferences.removeObject(forKey: "externalAppBookmark")
      }
    }

    package static func clearExternalApp(_ preferences: UserDefaults) {
      preferences.removeObject(forKey: "externalAppBookmark")
    }

    @MainActor package static func refreshExternalApp(_ preferences: UserDefaults) {
      _ = resolveBookmarkedApp(preferences)
    }

    @MainActor private static func resolveBookmarkedApp(_ preferences: UserDefaults) -> URL? {
      guard let data = preferences.data(forKey: "externalAppBookmark") else { return nil }
      var stale = false
      guard
        let url = try? URL(
          resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
          relativeTo: nil, bookmarkDataIsStale: &stale)
      else { return nil }
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      guard url.path.hasSuffix(".app"), FileManager.default.fileExists(atPath: url.path) else {
        return nil
      }
      if stale || preferences.string(forKey: "externalApp") != url.path {
        rememberExternalApp(url, preferences: preferences)
        preferences.set(url.path, forKey: "externalApp")
      }
      return url
    }
  #endif

  @MainActor static func chooseApp() -> URL? {
    let panel = NSOpenPanel()
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    panel.allowedContentTypes = [.applicationBundle]
    panel.prompt = tr("integration.choose")
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK else { return nil }
    return panel.url
  }
  @MainActor static func target(preferences: UserDefaults = AppEnvironment.current.preferences)
    -> URL?
  {
    #if QUAN_SANDBOX
      if let bookmarked = resolveBookmarkedApp(preferences) {
        return bookmarked
      }
    #endif
    if let path = preferences.string(forKey: "externalApp"), path.hasSuffix(".app"),
      FileManager.default.fileExists(atPath: path)
    {
      return URL(fileURLWithPath: path)
    }
    let chosen = chooseApp()
    #if QUAN_SANDBOX
      if let chosen, let configured = preferences.string(forKey: "externalApp"),
        !configured.isEmpty
      {
        preferences.set(chosen.path, forKey: "externalApp")
        rememberExternalApp(chosen, preferences: preferences)
      }
    #endif
    return chosen
  }
  @MainActor static func open(
    _ image: CGImage, with application: URL,
    preferences: UserDefaults = AppEnvironment.current.preferences,
    directory: URL = AppEnvironment.current.transfersDirectory
  ) async throws {
    let file = try await Task.detached { try ImageTransfer(image, in: directory).url }.value
    #if !QUAN_SANDBOX
      _ = preferences
    #endif
    var resolvedApp = application
    var scoped = false
    #if QUAN_SANDBOX
      if let data = preferences.data(forKey: "externalAppBookmark") {
        var stale = false
        if let bookmarked = try? URL(
          resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
          relativeTo: nil, bookmarkDataIsStale: &stale)
        {
          let didStart = bookmarked.startAccessingSecurityScopedResource()
          if bookmarked.standardizedFileURL == application.standardizedFileURL {
            resolvedApp = bookmarked
            scoped = didStart
          } else if didStart {
            bookmarked.stopAccessingSecurityScopedResource()
          }
        }
      }
    #endif
    defer { if scoped { resolvedApp.stopAccessingSecurityScopedResource() } }
    do {
      try Task.checkCancellation()
      _ = try await NSWorkspace.shared.open(
        [file], withApplicationAt: resolvedApp, configuration: .init())
    } catch {
      try? FileManager.default.removeItem(at: file)
      throw error
    }
  }
}

enum StatusGesture: String, CaseIterable {
  case left, right, middle, option
  var key: String { "status." + rawValue }
  var title: String {
    switch self {
    case .left: return tr("integration.left_click")
    case .right: return tr("integration.right_click")
    case .middle: return tr("integration.middle_click")
    case .option: return tr("integration.left_click_2")
    }
  }
  static func action(
    button: Int, modifiers: NSEvent.ModifierFlags,
    prefs: UserDefaults = AppEnvironment.current.preferences
  )
    -> ShortcutAction?
  {
    guard !modifiers.contains(.control) else { return nil }
    let gesture: Self
    switch button {
    case 0: gesture = modifiers.contains(.option) ? .option : .left
    case 1: gesture = .right
    case 2: gesture = .middle
    default: return nil
    }
    guard let value = prefs.string(forKey: gesture.key) else { return nil }
    return ShortcutAction.allCases.first { $0.id == value }
  }
}

extension Agent {
  @MainActor @objc func statusClick(_ sender: NSStatusBarButton) {
    statusClick(sender, event: NSApp.currentEvent)
  }
  @MainActor func statusClick(_ sender: NSStatusBarButton, event: NSEvent?) {
    if let event,
      [.leftMouseUp, .rightMouseUp, .otherMouseUp].contains(event.type),
      let action = StatusGesture.action(
        button: event.buttonNumber, modifiers: event.modifierFlags, prefs: environment.preferences)
    {
      ActionRegistry.run(action, environment: environment)
    } else {
      sender.highlight(true)
      defer { sender.highlight(false) }
      statusMenu?.popUp(
        positioning: nil,
        at: NSPoint(x: 0, y: sender.isFlipped ? sender.bounds.maxY : sender.bounds.minY), in: sender
      )
    }
  }
}

struct IntegrationSettings: View {
  var preferences: UserDefaults = AppEnvironment.current.preferences
  @Environment(\.dismiss) var dismiss
  @AppStorage("copyWithFile") var files = false
  @AppStorage("externalApp") var path = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(tr("integration.clipboard_and_external_app")).font(.headline)
      Toggle(
        tr("integration.include_a_png_file"),
        isOn: $files)
      HStack {
        Text(tr("integration.open_with"))
        Spacer()
        Text(
          path.isEmpty
            ? tr("integration.ask_each_time") : URL(fileURLWithPath: path).lastPathComponent
        )
        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).help(path)
        if !path.isEmpty {
          Button(tr("integration.clear")) {
            path = ""
            #if QUAN_SANDBOX
              ImageTransfer.clearExternalApp(preferences)
            #endif
          }
        }
        Button(tr("integration.choose_2")) {
          if let url = ImageTransfer.chooseApp() {
            #if QUAN_SANDBOX
              ImageTransfer.rememberExternalApp(url, preferences: preferences)
            #endif
            path = url.path
          }
        }
      }
      Text(
        tr("integration.file_copies_and_external")
      )
      .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Divider()
      Text(tr("integration.menu_bar_clicks")).font(.headline)
      ForEach(StatusGesture.allCases, id: \.self) { MouseActionRow(gesture: $0) }
      HStack {
        Text(tr("integration.control_click_always_opens"))
          .font(.caption)
          .foregroundStyle(.secondary)
        Spacer()
        Button(tr("advanced.done")) { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(20).frame(width: 430)
  }
}
private struct MouseActionRow: View {
  let gesture: StatusGesture
  @AppStorage var identifier: String
  init(gesture: StatusGesture) {
    self.gesture = gesture
    _identifier = AppStorage(wrappedValue: "", gesture.key)
  }
  var body: some View {
    HStack {
      Text(gesture.title)
      Spacer()
      Picker(gesture.title, selection: $identifier) {
        Text(tr("integration.show_menu")).tag("")
        ForEach(ShortcutAction.allCases, id: \.id) { Text($0.name).tag($0.id) }
      }.labelsHidden().frame(width: 220)
    }
  }
}

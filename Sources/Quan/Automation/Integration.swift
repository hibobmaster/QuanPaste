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
    if let path = preferences.string(forKey: "externalApp"), path.hasSuffix(".app"),
      FileManager.default.fileExists(atPath: path)
    {
      return URL(fileURLWithPath: path)
    }
    return chooseApp()
  }
  @MainActor static func open(
    _ image: CGImage, with application: URL,
    directory: URL = AppEnvironment.current.transfersDirectory
  ) async throws {
    let file = try await Task.detached { try ImageTransfer(image, in: directory).url }.value
    do {
      try Task.checkCancellation()
      _ = try await NSWorkspace.shared.open(
        [file], withApplicationAt: application, configuration: .init())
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
        if !path.isEmpty { Button(tr("integration.clear")) { path = "" } }
        Button(tr("integration.choose_2")) { if let url = ImageTransfer.chooseApp() { path = url.path } }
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

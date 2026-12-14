import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Only accept composited pixels. Never put a document or a history URL on the pasteboard.
struct ImageTransfer {
  static let directory = (VerificationScope.current?.root ?? FileManager.default.temporaryDirectory)
    .appendingPathComponent(
      "QuanPaste-Transfers", isDirectory: true)
  let url: URL
  let png: Data
  init(_ image: CGImage, in root: URL = Self.directory) throws {
    let fm = FileManager.default
    try fm.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    url = root.appendingPathComponent("QuanPaste-" + UUID().uuidString + ".png")
    png = try Codec.encode(image, Export(format: "PNG"))
    try png.write(to: url, options: .withoutOverwriting)
  }
  static func purge(in root: URL = directory, now: Date = Date()) {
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
    to pb: NSPasteboard = actionPasteboard
  ) async throws {
    if withFile || defaults.bool(forKey: "copyWithFile") {
      let file = try await Task.detached { try ImageTransfer(image) }.value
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
    panel.prompt = tr("选择", "Choose")
    NSApp.activate(ignoringOtherApps: true)
    guard panel.runModal() == .OK else { return nil }
    return panel.url
  }
  @MainActor static func target() -> URL? {
    if let path = defaults.string(forKey: "externalApp"), path.hasSuffix(".app"),
      FileManager.default.fileExists(atPath: path)
    {
      return URL(fileURLWithPath: path)
    }
    return chooseApp()
  }
  @MainActor static func open(_ image: CGImage, with app: URL) async throws {
    let file = try await Task.detached { try ImageTransfer(image).url }.value
    do {
      try Task.checkCancellation()
      _ = try await NSWorkspace.shared.open([file], withApplicationAt: app, configuration: .init())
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
    case .left: return tr("左键", "Left click")
    case .right: return tr("右键", "Right click")
    case .middle: return tr("中键", "Middle click")
    case .option: return tr("⌥ 左键", "⌥ Left click")
    }
  }
  static func action(button: Int, modifiers: NSEvent.ModifierFlags, prefs: UserDefaults = defaults)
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
      let action = StatusGesture.action(button: event.buttonNumber, modifiers: event.modifierFlags)
    {
      ActionRegistry.run(action)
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
      Text(tr("剪贴板与外部应用", "Clipboard and external app")).font(.headline)
      Toggle(tr("复制图片时同时复制 PNG 文件", "Include a PNG file when copying images"), isOn: $files)
      HStack {
        Text(tr("外部应用", "Open with"))
        Spacer()
        Text(
          path.isEmpty ? tr("每次询问", "Ask each time") : URL(fileURLWithPath: path).lastPathComponent
        )
        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).help(path)
        if !path.isEmpty { Button(tr("清除", "Clear")) { path = "" } }
        Button(tr("选择…", "Choose…")) { if let url = ImageTransfer.chooseApp() { path = url.path } }
      }
      Text(
        tr(
          "文件复制和外部处理会生成临时 PNG，启动时清理超过 24 小时的副本。",
          "File copies and external edits use temporary PNGs. Files older than 24 hours are removed at launch."
        )
      )
      .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Divider()
      Text(tr("菜单栏鼠标动作", "Menu bar clicks")).font(.headline)
      ForEach(StatusGesture.allCases, id: \.self) { MouseActionRow(gesture: $0) }
      HStack {
        Text(tr("按住 Control 点击始终打开菜单。", "Control-click always opens the menu.")).font(.caption)
          .foregroundStyle(.secondary)
        Spacer()
        Button(tr("完成", "Done")) { dismiss() }.keyboardShortcut(.defaultAction)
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
        Text(tr("显示菜单", "Show menu")).tag("")
        ForEach(ShortcutAction.allCases, id: \.id) { Text($0.name).tag($0.id) }
      }.labelsHidden().frame(width: 220)
    }
  }
}

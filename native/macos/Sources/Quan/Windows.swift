import ServiceManagement
import SwiftUI

final class Windows: NSObject, NSWindowDelegate {
  private var windows: [Bool: NSWindow] = [:]
  func theme() {
    switch defaults.string(forKey: "theme") {
    case "Light": NSApp.appearance = NSAppearance(named: .aqua)
    case "Dark": NSApp.appearance = NSAppearance(named: .darkAqua)
    default: NSApp.appearance = nil
    }
  }
  func open(_ history: Bool) {
    if windows[history] == nil {
      let w = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 800, height: 560),
        styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered,
        defer: false)
      w.isReleasedWhenClosed = false
      w.delegate = self
      w.title = history ? tr("截图历史", "History") : "QuanPaste"
      w.contentView =
        history ? NSHostingView(rootView: Gallery()) : NSHostingView(rootView: Preferences())
      w.contentMinSize = NSSize(width: 660, height: 420)
      w.center()
      windows[history] = w
    }
    NSApp.activate(ignoringOtherApps: true)
    windows[history]?.makeKeyAndOrderFront(nil)
  }
  func windowWillClose(_ notification: Notification) {
    guard let w = notification.object as? NSWindow else { return }
    windows = windows.filter { $0.value !== w }
    w.contentView = nil
  }
}

struct Preferences: View {
  @AppStorage("theme") var theme = "Auto"
  @AppStorage("path") var path = pictures
  @AppStorage("format") var format = "PNG"
  @AppStorage("mode") var mode = "LOSSLESS"
  @AppStorage("history") var history = true
  @AppStorage("limit") var limit = 100
  @AppStorage("quality") var quality = 90
  @State var section = 0
  @State var keys = (defaults.stringArray(forKey: "keys") ?? defaultKeys).joined(separator: ",")
  @State var count = String(defaults.integer(forKey: "limit"))
  @State var message = ""
  @State var screen = CGPreflightScreenCaptureAccess()
  @State var access = AXIsProcessTrusted()
  @State var login = SMAppService.mainApp.status
  let titles =
    zh
    ? ["通用", "快捷键", "图片保存", "历史记录", "隐私与权限", "关于"]
    : ["General", "Shortcuts", "Export", "History", "Privacy", "About"]
  let symbols = ["gearshape", "keyboard", "photo", "clock", "hand.raised", "info.circle"]
  var body: some View {
    NavigationSplitView {
      List(selection: $section) {
        ForEach(0..<titles.count, id: \.self) { i in
          Label(titles[i], systemImage: symbols[i]).tag(i)
        }
      }.navigationSplitViewColumnWidth(180)
    } detail: {
      Form {
        switch section {
        case 0:
          Picker(tr("外观", "Appearance"), selection: $theme) {
            Text(tr("跟随系统", "System")).tag("Auto")
            Text(tr("浅色", "Light")).tag("Light")
            Text(tr("深色", "Dark")).tag("Dark")
          }.onChange(of: theme) { app.windowsUI.theme() }
          Toggle(
            tr("登录时启动", "Launch at login"),
            isOn: Binding(
              get: { login == .enabled },
              set: { enabled in
                do {
                  if enabled {
                    try SMAppService.mainApp.register()
                  } else {
                    try SMAppService.mainApp.unregister()
                  }
                } catch { Quan.alert(error.localizedDescription) }
                login = SMAppService.mainApp.status
              }))
          if login == .requiresApproval {
            Button(tr("打开登录项设置", "Open Login Items")) {
              SMAppService.openSystemSettingsLoginItems()
            }
          }
        case 1:
          Text(
            tr(
              "截图、贴图、隐藏、取色、历史（⌥ + 字母或 F1、F3）",
              "Capture, pin, hide, color, history (⌥ + letter or F1, F3)"))
          TextField(tr("按键", "Keys"), text: $keys)
          HStack {
            Button("F1 / F3") { keys = "F1,F3,H,C,R" }
            Button(tr("恢复默认", "Defaults")) { keys = defaultKeys.joined(separator: ",") }
            Spacer()
            Button(tr("应用", "Apply")) {
              guard let k = validKeys(keys) else {
                message = tr("请输入五个不同的按键", "Enter five distinct keys")
                return
              }
              defaults.set(k, forKey: "keys")
              app.bind()
              message =
                app.keys.count == 5
                ? tr("已保存", "Saved") : tr("快捷键冲突，请检查菜单中的 ⚠", "Conflict. Check ⚠ in the menu.")
            }
          }
          Text(message)
        case 2:
          Picker(tr("格式", "Format"), selection: $format) {
            ForEach(["PNG", "JPEG", "WEBP"], id: \.self) { Text($0) }
          }
          if format == "WEBP" {
            Picker(tr("压缩方式", "Compression"), selection: $mode) {
              Text(tr("无损", "Lossless")).tag("LOSSLESS")
              Text(tr("有损", "Lossy")).tag("LOSSY")
            }
          }
          if format == "JPEG" || format == "WEBP" && mode == "LOSSY" {
            Slider(
              value: Binding(get: { Double(quality) }, set: { quality = Int($0) }), in: 1...100,
              step: 1
            ) { Text(tr("质量", "Quality") + " \(quality)") }
          }
          LabeledContent(tr("保存目录", "Folder")) {
            Text(path).truncationMode(.middle).lineLimit(1).help(path)
            Button(tr("选择…", "Choose…")) {
              let p = NSOpenPanel()
              p.canChooseFiles = false
              p.canChooseDirectories = true
              p.canCreateDirectories = true
              if p.runModal() == .OK, let url = p.url { path = url.path }
            }
          }
        case 3:
          Toggle(tr("在本机保留截图", "Keep screenshots locally"), isOn: $history)
          HStack {
            TextField(tr("保留上限", "Limit"), text: $count)
            Button(tr("应用", "Apply")) {
              guard let n = Int(count), n > 0 else {
                count = String(limit)
                return
              }
              limit = n
              if history {
                Task {
                  do {
                    try await Store.shared.trim(n)
                    NotificationCenter.default.post(name: .shotsChanged, object: nil)
                  } catch { Quan.alert(error.localizedDescription) }
                }
              }
            }
          }
          Text(
            tr(
              "降低上限会删除较早截图。关闭记录保留已有图片。",
              "Lowering the limit deletes older shots. Disabling history keeps existing images.")
          ).foregroundStyle(.secondary)
          Button(tr("打开截图历史", "Show history")) { app.windowsUI.open(true) }
        case 4:
          permission(.screen, screen)
          permission(.accessibility, access)
        default:
          HStack {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 80, height: 80)
            VStack(alignment: .leading) {
              Text("QuanPaste").font(.title)
              Text("0.2.0 · MIT")
            }
          }
        }
      }.formStyle(.grouped).navigationTitle(titles[section])
    }.onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in
      screen = CGPreflightScreenCaptureAccess()
      access = AXIsProcessTrusted()
      login = SMAppService.mainApp.status
    }
  }
  func permission(_ p: PrivacyPane, _ enabled: Bool) -> some View {
    LabeledContent(p.section) {
      Text(enabled ? tr("已授权", "Allowed") : tr("未授权", "Not allowed")).foregroundStyle(.secondary)
      Button(tr("打开设置", "Settings")) { p.open() }
    }
  }
}

final class Thumbnails: ObservableObject {
  let cache = NSCache<NSString, NSImage>()
  init() { cache.totalCostLimit = 16 * 1024 * 1024 }
  @MainActor func get(_ id: String) async -> NSImage? {
    if let hit = cache.object(forKey: id as NSString) { return hit }
    guard !Task.isCancelled, let img = try? await Store.shared.load(id, true),
      !Task.isCancelled else { return nil }
    let image = NSImage(cgImage: img, size: .zero)
    cache.setObject(image, forKey: id as NSString, cost: img.bytesPerRow * img.height)
    return image
  }
}
struct Gallery: View {
  @StateObject var thumbs = Thumbnails()
  @State var ids = [String]()
  @State var confirm = false
  @State var revision = 0
  var body: some View {
    VStack {
      HStack {
        Text(tr("截图历史", "History") + " · \(ids.count)").font(.title2.bold())
        Spacer()
        Button(tr("清空", "Clear")) { confirm = true }.disabled(ids.isEmpty)
          .confirmationDialog(tr("永久删除全部截图历史？", "Delete all history?"), isPresented: $confirm) {
            Button(tr("全部删除", "Delete all"), role: .destructive) {
              Task {
                do {
                  try await Store.shared.trim(0)
                  thumbs.cache.removeAllObjects()
                  revision += 1
                } catch { Quan.alert(error.localizedDescription) }
              }
            }
          }
      }
      if ids.isEmpty {
        ContentUnavailableView(tr("暂无截图", "No screenshots"), systemImage: "photo")
      } else {
        ScrollView {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 225), spacing: 14)], spacing: 14) {
            ForEach(ids, id: \.self) { id in
              Card(id: id, thumbs: thumbs) { revision += 1 }
            }
          }
        }
      }
    }.padding(20)
      .task(id: revision) {
        do { ids = try await Store.shared.ids() } catch { Quan.alert(error.localizedDescription) }
      }
      .onReceive(NotificationCenter.default.publisher(for: .shotsChanged)) { _ in revision += 1 }
      .onDisappear { thumbs.cache.removeAllObjects() }
  }
}
struct Card: View {
  let id: String
  let thumbs: Thumbnails
  let refresh: () -> Void
  @State var preview: NSImage?
  @State var missing = false
  var body: some View {
    VStack {
      ZStack {
        Color.secondary.opacity(0.08)
        if let preview {
          Image(nsImage: preview).resizable().scaledToFit()
        } else if missing {
          Text(tr("缩略图不可用", "Preview unavailable"))
        } else {
          ProgressView()
        }
      }.frame(height: 136).clipShape(RoundedRectangle(cornerRadius: 8))
      HStack {
        Button(tr("复制", "Copy")) { act(0) }
        Button(tr("贴图", "Pin")) { act(1) }
        Menu(tr("保存", "Save")) {
          Button(tr("默认格式", "Default format")) { act(2) }
          Button("WebP") { act(3) }
        }.fixedSize()
        Spacer()
        Button(role: .destructive) {
          act(4)
        } label: {
          Image(systemName: "trash")
        }
      }.controlSize(.small)
    }.task(id: id) {
      let image = await thumbs.get(id)
      if !Task.isCancelled {
        preview = image
        missing = image == nil
      }
    }.onDisappear { preview = nil }
  }
  func act(_ n: Int) {
    Task { @MainActor in
      do {
        if n == 4 {
          try await Store.shared.remove(id)
          thumbs.cache.removeObject(forKey: id as NSString)
          refresh()
          return
        }
        let img = try await Store.shared.load(id)
        let display = NSImage(cgImage: img, size: .zero)
        switch n {
        case 0:
          NSPasteboard.general.clearContents()
          NSPasteboard.general.writeObjects([display])
        case 1: app.pin(display)
        default:
          var config = Export()
          if n == 3 { config.format = "WEBP" }
          let file = try await Store.shared.export(img, config)
          NSWorkspace.shared.activateFileViewerSelecting([file])
        }
      } catch { Quan.alert(error.localizedDescription) }
    }
  }
}

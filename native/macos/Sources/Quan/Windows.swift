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
  private var previous: NSRunningApplication?
  func dismissHistory() {
    let target = previous
    windows[true]?.close()
    target?.activate()
  }
  func open(_ history: Bool) {
    if history, let front = NSWorkspace.shared.frontmostApplication,
      front.processIdentifier != getpid()
    {
      previous = front
    }
    if windows[history] == nil {
      let w = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: history ? 960 : 800, height: history ? 680 : 560),
        styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered,
        defer: false)
      w.isReleasedWhenClosed = false
      w.delegate = self
      if history { w.identifier = NSUserInterfaceItemIdentifier("QuanPaste.History") }
      w.title = history ? tr("截图历史", "History") : "QuanPaste"
      w.contentView =
        history ? NSHostingView(rootView: Gallery()) : NSHostingView(rootView: Preferences())
      w.contentMinSize = history ? NSSize(width: 680, height: 460) : NSSize(width: 660, height: 420)
      w.center()
      windows[history] = w
    }
    NSApp.activate(ignoringOtherApps: true)
    windows[history]?.makeKeyAndOrderFront(nil)
  }
  func windowWillClose(_ notification: Notification) {
    guard let w = notification.object as? NSWindow else { return }
    if windows[true] === w { previous = nil }
    windows = windows.filter { $0.value !== w }
    w.contentView = nil
  }
}

struct Preferences: View {
  @AppStorage("theme") var theme = "Auto"
  @AppStorage("path") var path = pictures
  @AppStorage("format") var format = "PNG"
  @AppStorage("mode") var mode = "LOSSLESS"
  @AppStorage("quality") var quality = 90
  @State var section = 0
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
        case 1: ShortcutSettings()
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
              if p.runModal() == .OK, let url = p.url {
                path = url.path
                defaults.removeObject(forKey: "lastSaveDirectory")
              }
            }
          }
          Text(tr("保存时可更改位置。下次会打开上次保存成功的目录，重新选择此目录可重置。",
            "The save dialog remembers the last folder used. Choose a folder here to reset it."))
            .font(.caption).foregroundStyle(.secondary)
        case 3: HistorySettings()
        case 4:
          permission(.screen, screen)
          permission(.accessibility, access)
        default:
          HStack {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 80, height: 80)
            VStack(alignment: .leading) {
              Text("QuanPaste").font(.title)
              Text("0.3.0 · MIT")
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

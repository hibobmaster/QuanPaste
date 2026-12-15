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
  @MainActor func languageChanged() {
    windows[true]?.title = tr("截图历史", "截圖歷史", "History")
    app.rebuildStatusMenu()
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
        contentRect: NSRect(
          x: 0, y: 0, width: history ? 960 : Preferences.width, height: history ? 680 : 200),
        styleMask: history
          ? [.titled, .closable, .resizable, .miniaturizable]
          : [.titled, .closable, .miniaturizable], backing: .buffered,
        defer: false)
      w.isReleasedWhenClosed = false
      w.delegate = self
      if history { w.identifier = NSUserInterfaceItemIdentifier("QuanPaste.History") }
      w.title = history ? tr("截图历史", "截圖歷史", "History") : "QuanPaste"
      if history {
        w.contentView = NSHostingView(rootView: Gallery().defaultAppStorage(defaults))
        w.contentMinSize = NSSize(width: 680, height: 460)
      } else {
        let host = NSHostingView(
          rootView: Preferences { [weak w] height in
            w?.fitPreferences(height)
          }.defaultAppStorage(defaults))
        let initialHeight = host.intrinsicContentSize.height
        host.sizingOptions = []
        w.contentView = host
        w.fitPreferences(initialHeight)
      }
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

extension NSWindow {
  func fitPreferences(_ height: CGFloat) {
    guard height > 0 else { return }
    let size = NSSize(width: Preferences.width, height: ceil(height))
    var target = frameRect(forContentRect: NSRect(origin: .zero, size: size))
    guard target.size != frame.size else { return }
    target.origin = NSPoint(x: frame.minX, y: frame.maxY - target.height)
    if let screen { target.origin.y = max(target.minY, screen.visibleFrame.minY) }
    setFrame(
      target, display: true,
      animate: isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
  }
}

extension View {
  func settingsRow() -> some View {
    frame(maxWidth: .infinity, minHeight: 28, alignment: .leading).padding(.vertical, 7)
  }

  func settingsCard() -> some View {
    padding(.horizontal, 14)
      .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .separatorColor)))
  }

  func settingsNote(indent: CGFloat = 14) -> some View {
    font(.system(size: 12)).foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, indent)
  }
}

struct SettingsControl<Content: View>: View {
  let title: String
  let content: Content

  init(_ title: String, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
  }

  var body: some View {
    HStack(spacing: 8) {
      Text(title).fixedSize()
      Spacer(minLength: 16)
      content
    }.settingsRow()
  }
}

struct SettingsMenu<Content: View>: View {
  let title: String
  @ViewBuilder let content: () -> Content
  @State private var hovered = false

  var body: some View {
    Menu(content: content) {
      HStack(spacing: 10) {
        Text(title)
        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
          .foregroundStyle(.secondary)
      }
      .padding(.horizontal, 11).frame(height: 27)
      .background(
        Color.primary.opacity(hovered ? 0.11 : 0.07), in: RoundedRectangle(cornerRadius: 8)
      )
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12)))
      .contentShape(Rectangle())
    }
    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    .onHover { hovered = $0 }
  }
}

struct Preferences: View {
  static let width: CGFloat = 540
  var fit: (CGFloat) -> Void
  var store: Store = .shared
  @AppStorage("restorePins") var restorePins = false
  @AppStorage("theme") var theme = "Auto"
  @AppStorage(AppLanguage.preferenceKey) var language = AppLanguage.system.rawValue
  @AppStorage("path") var path = pictures
  @AppStorage("format") var format = "PNG"
  @AppStorage("mode") var mode = "LOSSLESS"
  @AppStorage("quality") var quality = 90
  @State var hoveredTab: Int?
  @State var folderHovered = false
  @State var integrations = false
  @State var showLicense = false
  @State var section = 0
  @State var screen = CGPreflightScreenCaptureAccess()
  @State var access = AXIsProcessTrusted()
  @State var posting = CGPreflightPostEventAccess()
  @State var login = SMAppService.mainApp.status
  var titles: [String] {
    [
      tr("通用", "一般", "General"),
      tr("快捷键", "快速鍵", "Shortcuts"),
      tr("图片保存", "圖片儲存", "Export"),
      tr("历史记录", "歷史記錄", "History"),
      tr("隐私与权限", "隱私權與權限", "Privacy"),
      tr("关于", "關於", "About"),
    ]
  }
  let symbols = ["gearshape", "keyboard", "photo", "clock", "hand.raised", "info.circle"]

  var body: some View {
    VStack(spacing: 18) {
      HStack(spacing: 4) {
        ForEach(titles.indices, id: \.self) { i in
          let selected = section == i
          Button {
            section = i
          } label: {
            VStack(spacing: 3) {
              Image(systemName: symbols[i]).font(.system(size: 18)).frame(width: 18, height: 18)
              Text(titles[i]).font(.system(size: 12, weight: .medium))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 5)
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .background(
              Color.primary.opacity(selected ? 0.10 : hoveredTab == i ? 0.05 : 0),
              in: RoundedRectangle(cornerRadius: 9)
            )
            .overlay(
              RoundedRectangle(cornerRadius: 9).strokeBorder(
                Color.primary.opacity(selected ? 0.08 : 0))
            )
            .contentShape(Rectangle())
          }.buttonStyle(.plain)
            .onHover { inside in
              if inside { hoveredTab = i } else if hoveredTab == i { hoveredTab = nil }
            }.accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      switch section {
      case 0: general
      case 1: ShortcutSettings()
      case 2: exportSettings
      case 3: HistorySettings(store: store)
      case 4:
        VStack(spacing: 0) {
          permission(.screen, screen)
          Divider()
          permission(.accessibility, access)
          Divider()
          SettingsControl(tr("发送滚动事件", "傳送捲動事件", "Post scroll events")) {
            if posting {
              Text(tr("已授权", "已授權", "Allowed")).foregroundStyle(.secondary)
            } else {
              Button(tr("请求授权", "請求授權", "Request access")) {
                posting = CGRequestPostEventAccess()
              }
            }
          }
          Divider()
          Text(
            tr(
              "OCR 仅在本机运行，搜索索引未加密。", "OCR 僅在本機執行，搜尋索引未加密。",
              "OCR runs locally. The search index is not encrypted.")
          )
            .settingsNote()
          Button(tr("选择自动遮挡的敏感信息…", "選擇自動遮蔽的敏感資訊…", "Choose sensitive data to mask…")) {
            SensitiveCategory.settings()
          }.settingsRow()
        }.settingsCard()
      default: about.padding(.top, 9)
      }
    }
    .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 24).frame(width: Self.width)
    .fixedSize(horizontal: false, vertical: true)
    .background(Color(nsColor: .windowBackgroundColor))
    .background(
      GeometryReader { proxy in
        Color.clear.task(id: proxy.size.height) { fit(proxy.size.height) }
      }
    )
    .frame(maxHeight: .infinity, alignment: .top)
    .environment(\.locale, AppLanguage.resolve(selection: AppLanguage(rawValue: language) ?? .system).locale)
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in
      screen = CGPreflightScreenCaptureAccess()
      access = AXIsProcessTrusted()
      posting = CGPreflightPostEventAccess()
      login = SMAppService.mainApp.status
    }
  }
  private var general: some View {
    let selectedLanguage = AppLanguage(rawValue: language) ?? .system
    return VStack(spacing: 0) {
      SettingsControl(tr("外观", "外觀", "Appearance")) {
        Picker("", selection: $theme) {
          Text(tr("跟随系统", "跟隨系統", "System")).tag("Auto")
          Text(tr("浅色", "淺色", "Light")).tag("Light")
          Text(tr("深色", "深色", "Dark")).tag("Dark")
        }.pickerStyle(.segmented).frame(width: 196).labelsHidden().accessibilityLabel(
          tr("外观", "外觀", "Appearance"))
      }.onChange(of: theme) { app.windowsUI.theme() }
      Divider()
      SettingsControl(tr("语言", "語言", "Language")) {
        SettingsMenu(title: selectedLanguage.displayName) {
          Picker("", selection: $language) {
            ForEach(AppLanguage.allCases, id: \.rawValue) { option in
              Text(option.displayName).tag(option.rawValue)
            }
          }.pickerStyle(.inline).labelsHidden()
        }.accessibilityLabel(tr("语言", "語言", "Language")).accessibilityValue(
          selectedLanguage.displayName)
      }.onChange(of: language) { app.windowsUI.languageChanged() }
      Divider()
      SettingsControl(tr("登录时启动", "登入時啟動", "Launch at login")) {
        Toggle(
          "",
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
            })
        ).labelsHidden().toggleStyle(.switch).controlSize(.small).accessibilityLabel(
          tr("登录时启动", "登入時啟動", "Launch at login"))
      }
      Divider()
      SettingsControl(tr("重启恢复贴图", "重啟後恢復貼圖", "Restore pins after restart")) {
        Toggle("", isOn: $restorePins).toggleStyle(.switch).controlSize(.small).labelsHidden()
          .help(
            tr(
              "独立保存未关闭的贴图，包括剪贴板内容。关闭此项将清理这些副本。",
              "獨立儲存未關閉的貼圖，包含剪貼簿內容。關閉此項將清理這些副本。",
              "Store open pins, including clipboard contents, separately. Turning this off removes these copies."
            )
          )
          .onChange(of: restorePins) { app.pinManager.enableRestoration(restorePins) }
      }
      Divider()
      SettingsControl(tr("剪贴板、外部应用与菜单栏", "剪貼簿、外部 App 與選單列", "Clipboard, external app and menu bar")) {
        Button(tr("配置…", "設定…", "Configure…")) { integrations = true }
          .sheet(isPresented: $integrations) { IntegrationSettings() }
      }
      if login == .requiresApproval {
        Divider()
        Button(tr("打开登录项设置", "打開登入項目設定", "Open Login Items")) {
          SMAppService.openSystemSettingsLoginItems()
        }.settingsRow()
      }
    }.settingsCard()
  }
  private var exportSettings: some View {
    VStack(spacing: 7) {
      VStack(spacing: 0) {
        SettingsControl(tr("格式", "格式", "Format")) {
          SettingsMenu(title: format) {
            Picker("", selection: $format) {
              ForEach(["PNG", "JPEG", "WEBP"], id: \.self) { Text($0) }
            }.pickerStyle(.inline).labelsHidden()
          }.accessibilityLabel(tr("格式", "格式", "Format")).accessibilityValue(format)
        }
        if format == "WEBP" {
          Divider()
          SettingsControl(tr("压缩方式", "壓縮方式", "Compression")) {
            SettingsMenu(
              title: mode == "LOSSY"
                ? tr("有损", "失真", "Lossy") : tr("无损", "無失真", "Lossless")
            ) {
              Picker("", selection: $mode) {
                Text(tr("无损", "無失真", "Lossless")).tag("LOSSLESS")
                Text(tr("有损", "失真", "Lossy")).tag("LOSSY")
              }.pickerStyle(.inline).labelsHidden()
            }.accessibilityLabel(tr("压缩方式", "壓縮方式", "Compression")).accessibilityValue(
              mode == "LOSSY" ? tr("有损", "失真", "Lossy") : tr("无损", "無失真", "Lossless"))
          }
        }
        if format == "JPEG" || format == "WEBP" && mode == "LOSSY" {
          Divider()
          SettingsControl(tr("质量", "品質", "Quality") + " \(quality)") {
            Slider(
              value: Binding(get: { Double(quality) }, set: { quality = Int($0) }), in: 1...100,
              step: 1
            ) { Text(tr("质量", "品質", "Quality")) }.labelsHidden().frame(width: 260)
          }
        }
        Divider()
        FrameSettings()
        Divider()
        SettingsControl(tr("保存目录", "儲存資料夾", "Folder")) {
          Button {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
          } label: {
            HStack(spacing: 4) {
              Image(systemName: "folder").foregroundStyle(.secondary).frame(width: 20, height: 20)
              Text((path as NSString).abbreviatingWithTildeInPath)
                .truncationMode(.middle).lineLimit(1)
                .foregroundStyle(Color.primary.opacity(folderHovered ? 1 : 0.85))
                .underline(folderHovered)
            }
          }.buttonStyle(.plain).help(path)
            .onHover { inside in
              guard inside != folderHovered else { return }
              folderHovered = inside
              if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }.onDisappear {
              if folderHovered {
                NSCursor.pop()
                folderHovered = false
              }
            }
          Button(tr("选择…", "選擇…", "Choose…")) {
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
      }.settingsCard()
      Text(
        tr(
          "选择的文件夹用于下次保存。之后会记住上次保存成功的文件夹。",
          "所選資料夾將用於下次儲存。之後會記住上次成功儲存的資料夾。",
          "Choose where the next save dialog opens. After a successful save, it remembers the folder you used."
        )
      ).settingsNote()
    }
  }

  private func permission(_ p: PrivacyPane, _ enabled: Bool) -> some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 9) {
          Text(p.section).fontWeight(.medium)
          HStack(spacing: 4) {
            Circle().fill(enabled ? Color.green : Color.orange).frame(width: 7, height: 7)
            Text(enabled ? tr("已授权", "已授權", "Allowed") : tr("未授权", "未授權", "Not allowed"))
              .font(.system(size: 11)).foregroundStyle(.secondary)
          }
        }.fixedSize()
        Text(
          p == .screen
            ? tr(
              "macOS 将屏幕和音频归为一项。QuanPaste 只截取画面，不录音。",
              "macOS 將螢幕和音訊歸為一項。QuanPaste 只擷取畫面，不錄音。",
              "macOS groups screen and audio access. QuanPaste captures only pixels, never audio.")
            : tr(
              "用于选择父子控件。自动滚动还需要发送事件的权限，手动框选和滚动不受影响。",
              "用於選擇父子控制項。自動捲動還需要傳送事件的權限，手動框選和捲動不受影響。",
              "Enables control selection. Auto-scroll also needs event access. You can always select and scroll manually."
            )
        )
        .settingsNote(indent: 0)
      }
      Spacer(minLength: 16)
      Group {
        if enabled {
          Button(tr("设置", "設定", "Settings")) { p.open() }.buttonStyle(.plain).foregroundStyle(.secondary)
        } else {
          Button(tr("打开设置", "打開設定", "Open Settings")) { p.open() }.buttonStyle(.bordered)
        }
      }.fixedSize()
    }.padding(.vertical, 14)
  }

  private var about: some View {
    let version =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.8.0"
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "8"
    return VStack(spacing: 6) {
      Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
        .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
      Text("QuanPaste").font(.title.bold())
      Text(
        tr("版本 ", "版本 ", "Version ") + version + " (Build " + build + ") · "
          + tr("MIT 许可", "MIT 授權條款", "MIT License")
      )
      .foregroundStyle(.secondary)
      if let url = Bundle.main.url(forResource: "LICENSE", withExtension: nil),
        let license = try? String(contentsOf: url, encoding: .utf8)
      {
        Button(tr("查看许可", "檢視授權條款", "View License")) { showLicense = true }
          .padding(.top, 8)
          .sheet(isPresented: $showLicense) {
            VStack(alignment: .trailing, spacing: 16) {
              ScrollView { Text(license).textSelection(.enabled) }
              Button(tr("完成", "完成", "Done")) { showLicense = false }.keyboardShortcut(.defaultAction)
            }.padding(20).frame(width: 480, height: 400)
          }
      }
    }
  }
}

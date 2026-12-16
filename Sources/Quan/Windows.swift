import ServiceManagement
import SwiftUI

@MainActor final class Windows: NSObject, NSWindowDelegate {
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

  func settingsCard(padding: CGFloat = 14) -> some View {
    self.padding(.horizontal, padding)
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

struct Preferences: View {
  static let width: CGFloat = 540
  var fit: (CGFloat) -> Void
  var store: Store = .shared
  var aboutInfo: AboutMetadata = AboutMetadata()
  @AppStorage("restorePins") var restorePins = false
  @AppStorage("theme") var theme = "Auto"
  @AppStorage(AppLanguage.preferenceKey) var language = AppLanguage.system.rawValue
  @AppStorage("path") var path = pictures
  @AppStorage("format") var format = "PNG"
  @AppStorage("mode") var mode = "LOSSLESS"
  @AppStorage("quality") var quality = 90
  @Environment(\.colorScheme) private var colorScheme
  @State var hoveredTab: Int?
  @State var folderHovered = false
  @State var integrations = false
  @State var activeAboutDocument: AboutDocument?
  @State var showRedactionRules = false
  @State var customizeToolbar = false
  @State var section = 0
  @State var screen = CGPreflightScreenCaptureAccess()
  @State var access = AXIsProcessTrusted()
  @State var posting = PrivacyPane.hasPostEventAccess()
  @State var login = SMAppService.mainApp.status
  @State var redactionCount = SensitiveCategory.enabled().count
  @State var toolbarPinnedCount = ToolbarConfig.load().pinned.count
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
  let symbols = ["gearshape", "keyboard", "photo", "clock", "shield", "info.circle"]

  private func tabPillFill(selected: Bool, hovered: Bool) -> Color {
    if selected {
      return colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)
    }
    if hovered {
      return colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.035)
    }
    return .clear
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 2) {
        ForEach(titles.indices, id: \.self) { i in
          let selected = section == i
          Button {
            section = i
          } label: {
            VStack(spacing: 3) {
              Image(systemName: symbols[i])
                .font(.system(size: 18))
                .frame(width: 18, height: 18)
              Text(titles[i])
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .background(
              tabPillFill(selected: selected, hovered: hoveredTab == i),
              in: RoundedRectangle(cornerRadius: 9)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9))
          }.buttonStyle(.plain)
            .onHover { inside in
              if inside { hoveredTab = i } else if hoveredTab == i { hoveredTab = nil }
            }.accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      .padding(.horizontal, 12)
      .padding(.top, 12)
      .padding(.bottom, 10)

      Divider()

      Group {
        switch section {
        case 0: general
        case 1: ShortcutSettings()
        case 2: exportSettings
        case 3: HistorySettings(store: store)
        case 4: privacySettings
        default: about.padding(.top, 9)
        }
      }
      .padding(.horizontal, 24)
      .padding(.top, 16)
      .padding(.bottom, 20)
    }
    .frame(width: Self.width)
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
      NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
    ) { _ in
      redactionCount = SensitiveCategory.enabled().count
      toolbarPinnedCount = ToolbarConfig.load().pinned.count
    }
    .onReceive(
      NotificationCenter.default.publisher(for: .captureToolbarDidChange)
    ) { _ in
      toolbarPinnedCount = ToolbarConfig.load().pinned.count
    }
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in
      screen = CGPreflightScreenCaptureAccess()
      access = AXIsProcessTrusted()
      posting = PrivacyPane.hasPostEventAccess()
      login = SMAppService.mainApp.status
      redactionCount = SensitiveCategory.enabled().count
      toolbarPinnedCount = ToolbarConfig.load().pinned.count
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
        Picker(tr("语言", "語言", "Language"), selection: $language) {
          ForEach(AppLanguage.allCases, id: \.rawValue) { option in
            Text(option.displayName).tag(option.rawValue)
          }
        }.labelsHidden().fixedSize().accessibilityLabel(tr("语言", "語言", "Language"))
          .accessibilityValue(selectedLanguage.displayName)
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
      Divider()
      SettingsControl(tr("截图工具栏", "截圖工具列", "Capture toolbar")) {
        HStack(spacing: 10) {
          Text(
            tr(
              "\(toolbarPinnedCount) 项常驻", "\(toolbarPinnedCount) 項常駐",
              "\(toolbarPinnedCount) pinned"
            )
          )
          .font(.system(size: 12))
          .foregroundStyle(.secondary)
          Button(tr("自定义…", "自訂…", "Customize…")) { customizeToolbar = true }
            .sheet(isPresented: $customizeToolbar) {
              ToolbarSettingsSheet(prefs: defaults) { saved in
                toolbarPinnedCount = saved.pinned.count
              }
            }
        }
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
          Picker(tr("格式", "格式", "Format"), selection: $format) {
            ForEach(["PNG", "JPEG", "WEBP"], id: \.self) { Text($0).tag($0) }
          }.labelsHidden().fixedSize().accessibilityLabel(tr("格式", "格式", "Format"))
            .accessibilityValue(format)
        }
        if format == "WEBP" {
          Divider()
          SettingsControl(tr("压缩方式", "壓縮方式", "Compression")) {
            let compression =
              mode == "LOSSY" ? tr("有损", "失真", "Lossy") : tr("无损", "無失真", "Lossless")
            Picker(tr("压缩方式", "壓縮方式", "Compression"), selection: $mode) {
              Text(tr("无损", "無失真", "Lossless")).tag("LOSSLESS")
              Text(tr("有损", "失真", "Lossy")).tag("LOSSY")
            }.labelsHidden().fixedSize().accessibilityLabel(tr("压缩方式", "壓縮方式", "Compression"))
              .accessibilityValue(compression)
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

  private func privacySectionHeader(_ title: String) -> some View {
    Text(title)
      .font(.system(size: 12, weight: .medium))
      .foregroundStyle(.secondary)
      .padding(.leading, 4)
  }

  private var privacySettings: some View {
    VStack(alignment: .leading, spacing: 18) {
      VStack(alignment: .leading, spacing: 6) {
        privacySectionHeader(tr("系统权限", "系統權限", "System Permissions"))
        VStack(spacing: 0) {
          PrivacyPermissionRow(
            title: PrivacyPane.screen.section,
            subtitle: tr(
              "macOS 将画面与音频合并授权；QuanPaste 仅截取画面，绝不录音。",
              "macOS 將畫面與音訊合併授權；QuanPaste 僅擷取畫面，絕不錄音。",
              "macOS combines screen and audio permission; QuanPaste captures only the screen and never records audio."
            ),
            granted: screen
          ) {
            PrivacyPane.screen.open()
          }
          Divider()
          PrivacyPermissionRow(
            title: PrivacyPane.accessibility.section,
            subtitle: tr(
              "用于智能识别窗口与父子控件，手动框选不受影响。",
              "用於智慧辨識視窗與父子控制項，手動框選不受影響。",
              "Used to detect windows and UI controls automatically; manual selection is unaffected."
            ),
            granted: access
          ) {
            PrivacyPane.accessibility.open()
          }
          Divider()
          PrivacyPermissionRow(
            title: tr("发送滚动事件", "傳送捲動事件", "Post Scroll Events"),
            subtitle: tr(
              "用于长截图自动向下滚动页面，手动滚动不受影响。",
              "用於長截圖自動向下捲動頁面，手動捲動不受影響。",
              "Used to auto-scroll pages during long capture; manual scrolling is unaffected."
            ),
            granted: posting
          ) {
            if posting {
              PrivacyPane.accessibility.open()
            } else {
              posting = PrivacyPane.hasPostEventAccess()
              if !posting { PrivacyPane.accessibility.open() }
            }
          }
        }
        .settingsCard(padding: 16)
      }

      VStack(alignment: .leading, spacing: 0) {
        privacySectionHeader(tr("本地隐私与脱敏", "本機隱私與遮蔽", "Local Privacy & Redaction"))
          .padding(.bottom, 6)
        VStack(spacing: 0) {
          HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
              Text(tr("自动遮挡敏感信息", "自動遮蔽敏感資訊", "Auto-redact Sensitive Info"))
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.primary)
              Text(SensitiveCategory.redactionSubtitle(enabledCount: redactionCount))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            SecondaryBorderedButton(
              title: tr("配置规则...", "設定規則...", "Configure Rules...")
            ) {
              showRedactionRules = true
            }
            .fixedSize()
            .sheet(isPresented: $showRedactionRules) {
              RedactionRulesSheet(prefs: defaults) { saved in
                redactionCount = saved.count
              }
            }
          }
          .padding(.vertical, 13)
        }
        .settingsCard(padding: 16)

        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Image(systemName: "lock")
            .font(.system(size: 12, weight: .regular))
            .foregroundStyle(.secondary)
          Text(
            tr(
              "OCR 文字识别仅在本机离线运行，不会上传任何数据；本地历史搜索索引未加密存储。",
              "OCR 文字辨識僅在本機離線執行，不會上傳任何資料；本機歷史搜尋索引未加密儲存。",
              "OCR runs offline on your device with zero data uploaded; local history search index is stored unencrypted."
            )
          )
          .font(.system(size: 11.5))
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 9)
        .padding(.leading, 4)
      }
    }
  }

  private var about: some View {
    VStack(spacing: 14) {
      VStack(spacing: 6) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
          .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
        Text("QuanPaste").font(.title.bold())
        Text(aboutInfo.versionSummary)
          .font(.system(size: 12.5))
          .foregroundStyle(.secondary)
      }

      VStack(spacing: 0) {
        AboutActionRow(
          title: tr("项目仓库", "專案倉庫", "Repository"),
          subtitle: "github.com/hibobmaster/QuanPaste",
          buttonTitle: tr("打开", "打開", "Open"),
          externalLink: true
        ) {
          NSWorkspace.shared.open(AboutMetadata.repositoryURL)
        }
        Divider()
        AboutActionRow(
          title: tr("问题反馈", "問題回報", "Report an Issue"),
          subtitle: "GitHub Issues",
          buttonTitle: tr("打开", "打開", "Open"),
          externalLink: true
        ) {
          NSWorkspace.shared.open(AboutMetadata.issuesURL)
        }
        if aboutInfo.licenseText != nil {
          Divider()
          AboutActionRow(
            title: tr("软件许可", "軟體授權條款", "License"),
            subtitle: "MIT License",
            buttonTitle: tr("查看许可", "檢視授權條款", "View License")
          ) {
            activeAboutDocument = .license
          }
        }
        if aboutInfo.webpLicenseText != nil {
          Divider()
          AboutActionRow(
            title: tr("第三方许可", "第三方授權條款", "Third-Party Notices"),
            subtitle: "libwebp · BSD-3-Clause",
            buttonTitle: tr("查看声明", "檢視聲明", "View Notices")
          ) {
            activeAboutDocument = .thirdParty
          }
        }
      }
      .settingsCard(padding: 16)
    }
    .sheet(item: $activeAboutDocument) { document in
      AboutDocumentSheet(
        document: document,
        licenseText: aboutInfo.licenseText,
        webpLicenseText: aboutInfo.webpLicenseText
      )
    }
  }
}

struct AboutMetadata: Equatable {
  static let repositoryURL = URL(string: "https://github.com/hibobmaster/QuanPaste")!
  static let issuesURL = URL(string: "https://github.com/hibobmaster/QuanPaste/issues")!
  static let libwebpURL = URL(string: "https://chromium.googlesource.com/webm/libwebp")!
  static let fallbackVersion = "dev"
  static let fallbackBuild = "unknown"

  let version: String
  let build: String
  let licenseText: String?
  let webpLicenseText: String?

  init(bundle: Bundle = .main) {
    let license = bundle.url(forResource: "LICENSE", withExtension: nil).flatMap {
      try? String(contentsOf: $0, encoding: .utf8)
    }
    let webp = bundle.url(forResource: "WebP-LICENSE", withExtension: nil).flatMap {
      try? String(contentsOf: $0, encoding: .utf8)
    }
    self.init(
      infoDictionary: bundle.infoDictionary,
      licenseText: license,
      webpLicenseText: webp
    )
  }

  init(
    infoDictionary: [String: Any]?,
    licenseText: String? = nil,
    webpLicenseText: String? = nil
  ) {
    self.version = Self.normalizedInfoValue(
      infoDictionary?["CFBundleShortVersionString"],
      fallback: Self.fallbackVersion
    )
    self.build = Self.normalizedInfoValue(
      infoDictionary?["CFBundleVersion"],
      fallback: Self.fallbackBuild
    )
    self.licenseText = licenseText
    self.webpLicenseText = webpLicenseText
  }

  var versionSummary: String {
    tr("版本 ", "版本 ", "Version ") + version + " (Build " + build + ") · "
      + tr("MIT 许可", "MIT 授權條款", "MIT License")
  }

  private static func normalizedInfoValue(_ raw: Any?, fallback: String) -> String {
    guard let value = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
      !value.isEmpty
    else {
      return fallback
    }
    return value
  }
}

enum AboutDocument: String, Identifiable {
  case license
  case thirdParty

  var id: String { rawValue }
}

private struct AboutActionRow: View {
  let title: String
  let subtitle: String
  let buttonTitle: String
  var externalLink = false
  let action: () -> Void

  var body: some View {
    HStack(alignment: .center, spacing: 0) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(.primary)
        Text(subtitle)
          .font(.system(size: 11.5))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      Spacer(minLength: 16)
      SecondaryBorderedButton(
        title: buttonTitle,
        trailingSymbol: externalLink ? "arrow.up.right" : nil,
        action: action
      )
      .fixedSize()
    }
    .padding(.vertical, 9)
  }
}

struct AboutDocumentSheet: View {
  let document: AboutDocument
  let licenseText: String?
  let webpLicenseText: String?
  @Environment(\.dismiss) private var dismiss

  private var title: String {
    switch document {
    case .license:
      return tr("QuanPaste 许可", "QuanPaste 授權條款", "QuanPaste License")
    case .thirdParty:
      return tr("第三方开源许可", "第三方開源授權條款", "Third-Party Notices")
    }
  }

  private var subtitle: String {
    switch document {
    case .license:
      return "MIT License"
    case .thirdParty:
      return tr(
        "QuanPaste 使用以下开源组件",
        "QuanPaste 使用以下開源元件",
        "QuanPaste includes the following open-source software"
      )
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 3) {
        Text(title)
          .font(.system(size: 15.5, weight: .bold))
          .foregroundStyle(.primary)
        Text(subtitle)
          .font(.system(size: 12))
          .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 18)
      .padding(.top, 16)
      .padding(.bottom, 12)

      Divider()

      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          switch document {
          case .license:
            Text(licenseText ?? "")
              .font(.system(size: 12, design: .monospaced))
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          case .thirdParty:
            VStack(alignment: .leading, spacing: 6) {
              HStack(spacing: 8) {
                Text("libwebp")
                  .font(.system(size: 13.5, weight: .semibold))
                Text("BSD-3-Clause")
                  .font(.system(size: 11, weight: .medium))
                  .foregroundStyle(.secondary)
                  .padding(.horizontal, 7)
                  .padding(.vertical, 2)
                  .background(Color.primary.opacity(0.06), in: Capsule())
              }
              Button {
                NSWorkspace.shared.open(AboutMetadata.libwebpURL)
              } label: {
                HStack(spacing: 3) {
                  Text("chromium.googlesource.com/webm/libwebp")
                  Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .medium))
                }
                .font(.system(size: 11.5))
                .foregroundStyle(Color.accentColor)
              }
              .buttonStyle(.plain)
            }
            Divider()
            Text(webpLicenseText ?? "")
              .font(.system(size: 12, design: .monospaced))
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        .padding(18)
      }

      Divider()

      HStack {
        Spacer()
        Button(tr("完成", "完成", "Done")) { dismiss() }
          .keyboardShortcut(.defaultAction)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 12)
    }
    .frame(width: 500, height: 420)
    .background(Color(nsColor: .windowBackgroundColor))
  }
}

struct PrivacyPermissionRow: View {
  let title: String
  let subtitle: String
  let granted: Bool
  let action: () -> Void

  var body: some View {
    HStack(alignment: .center, spacing: 0) {
      VStack(alignment: .leading, spacing: 3) {
        Text(title)
          .font(.system(size: 13.5, weight: .semibold))
          .foregroundStyle(.primary)
        Text(subtitle)
          .font(.system(size: 12))
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 16)
      HStack(spacing: 10) {
        HStack(spacing: 5) {
          Circle()
            .fill(granted ? Color(nsColor: .systemGreen) : Color(nsColor: .systemOrange))
            .frame(width: 7, height: 7)
          Text(
            granted
              ? tr("已授权", "已授權", "Granted")
              : tr("未授权", "未授權", "Not Granted")
          )
          .font(.system(size: 12.5, weight: granted ? .regular : .medium))
          .foregroundStyle(
            granted
              ? AnyShapeStyle(.secondary)
              : AnyShapeStyle(Color(nsColor: .systemOrange))
          )
        }
        PermissionActionButton(granted: granted, action: action)
      }
      .fixedSize()
    }
    .padding(.vertical, 13)
  }
}

struct PermissionActionButton: View {
  let granted: Bool
  let action: () -> Void
  @Environment(\.colorScheme) private var colorScheme
  @State private var hovered = false

  private var quietFill: Color {
    if colorScheme == .dark {
      return Color.white.opacity(hovered ? 0.16 : 0.10)
    }
    return Color.black.opacity(hovered ? 0.11 : 0.06)
  }

  var body: some View {
    Button(action: action) {
      if granted {
        HStack(spacing: 3) {
          Text(tr("系统设置", "系統設定", "System Settings"))
          Image(systemName: "arrow.up.right")
            .font(.system(size: 10, weight: .medium))
        }
        .font(.system(size: 12.5))
        .foregroundStyle(.primary)
        .padding(.vertical, 5)
        .padding(.horizontal, 11)
        .background(quietFill, in: Capsule())
        .contentShape(Capsule())
      } else {
        Text(tr("前往授权", "前往授權", "Grant Access"))
          .font(.system(size: 12.5, weight: .medium))
          .foregroundStyle(.white)
          .padding(.vertical, 5)
          .padding(.horizontal, 12)
          .background(
            Color.accentColor.opacity(hovered ? 0.88 : 1),
            in: RoundedRectangle(cornerRadius: 7)
          )
          .contentShape(RoundedRectangle(cornerRadius: 7))
      }
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
    .accessibilityLabel(
      granted
        ? tr("系统设置", "系統設定", "System Settings")
        : tr("前往授权", "前往授權", "Grant Access")
    )
  }
}

struct SecondaryBorderedButton: View {
  let title: String
  var trailingSymbol: String? = nil
  let action: () -> Void
  @Environment(\.colorScheme) private var colorScheme
  @State private var hovered = false

  private var fill: Color {
    if colorScheme == .dark {
      return Color.white.opacity(hovered ? 0.14 : 0.09)
    }
    return hovered ? Color(white: 0.96) : Color.white
  }

  private var border: Color {
    colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.14)
  }

  var body: some View {
    Button(action: action) {
      HStack(spacing: 4) {
        Text(title)
        if let trailingSymbol {
          Image(systemName: trailingSymbol)
            .font(.system(size: 10, weight: .medium))
        }
      }
      .font(.system(size: 12.5))
      .foregroundStyle(.primary)
      .padding(.vertical, 5)
      .padding(.horizontal, 12)
        .background(fill, in: RoundedRectangle(cornerRadius: 7))
        .overlay(
          RoundedRectangle(cornerRadius: 7).strokeBorder(border, lineWidth: 1)
        )
        .shadow(
          color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.06),
          radius: 1,
          y: 0.5
        )
        .contentShape(RoundedRectangle(cornerRadius: 7))
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
  }
}

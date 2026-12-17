package import AppKit
import ServiceManagement
import SwiftUI

@MainActor package final class Windows: NSObject, NSWindowDelegate {
  private let environment: AppEnvironment
  private var windows: [Bool: NSWindow] = [:]
  init(environment: AppEnvironment = .current) {
    self.environment = environment
    super.init()
  }
  package func theme() {
    switch environment.preferences.string(forKey: "theme") {
    case "Light": NSApp.appearance = NSAppearance(named: .aqua)
    case "Dark": NSApp.appearance = NSAppearance(named: .darkAqua)
    default: NSApp.appearance = nil
    }
  }
  @MainActor func languageChanged() {
    windows[true]?.title = tr("history.history")
    environment.agent.rebuildStatusMenu()
  }
  private var previous: NSRunningApplication?
  package func dismissHistory() {
    let target = previous
    windows[true]?.close()
    target?.activate()
  }
  package func open(_ history: Bool) {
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
      w.title = history ? tr("history.history") : "QuanPaste"
      if history {
        w.contentView = NSHostingView(
          rootView: Gallery(environment: environment).defaultAppStorage(environment.preferences))
        w.contentMinSize = NSSize(width: 680, height: 460)
      } else {
        let host = NSHostingView(
          rootView: Preferences(environment: environment) { [weak w] height in
            w?.fitPreferences(height)
          }.defaultAppStorage(environment.preferences))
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
  package func windowWillClose(_ notification: Notification) {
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
  var environment: AppEnvironment
  var fit: (CGFloat) -> Void
  var store: Store
  var aboutInfo: AboutMetadata
  @AppStorage("restorePins") var restorePins = false
  @AppStorage("theme") var theme = "Auto"
  @AppStorage(AppLanguage.preferenceKey) var language = AppLanguage.system.rawValue
  @AppStorage var path: String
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
  @State var section: Int
  @State var screen: Bool
  @State var access: Bool
  @State var posting: Bool
  @State var login: SMAppService.Status
  @State var redactionCount: Int
  @State var toolbarPinnedCount: Int

  init(
    environment: AppEnvironment = .current,
    fit: @escaping (CGFloat) -> Void,
    store: Store? = nil,
    aboutInfo: AboutMetadata = AboutMetadata(),
    section: Int = 0,
    screen: Bool = CGPreflightScreenCaptureAccess(),
    access: Bool = PrivacyPane.accessibilityTrusted,
    posting: Bool? = nil,
    login: SMAppService.Status = SMAppService.mainApp.status,
    redactionCount: Int? = nil,
    toolbarPinnedCount: Int? = nil
  ) {
    self.environment = environment
    self.fit = fit
    self.store = store ?? environment.store
    self.aboutInfo = aboutInfo
    _path = AppStorage(wrappedValue: environment.picturesPath, "path")
    _section = State(initialValue: section)
    _screen = State(initialValue: screen)
    _access = State(initialValue: access)
    _posting = State(
      initialValue: posting ?? PrivacyPane.hasPostEventAccess(preferences: environment.preferences))
    _login = State(initialValue: login)
    _redactionCount = State(
      initialValue: redactionCount ?? SensitiveCategory.enabled(environment.preferences).count)
    _toolbarPinnedCount = State(
      initialValue: toolbarPinnedCount ?? ToolbarConfig.load(from: environment.preferences).pinned.count)
  }
  var titles: [String] {
    [
      tr("settings.general"),
      tr("settings.shortcuts"),
      tr("settings.export"),
      tr("actions.history"),
      tr("settings.privacy"),
      tr("settings.about"),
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
        case 1: ShortcutSettings(environment: environment)
        case 2: exportSettings
        case 3: HistorySettings(environment: environment, store: store)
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
      redactionCount = SensitiveCategory.enabled(environment.preferences).count
      toolbarPinnedCount = ToolbarConfig.load(from: environment.preferences).pinned.count
    }
    .onReceive(
      NotificationCenter.default.publisher(for: .captureToolbarDidChange)
    ) { _ in
      toolbarPinnedCount = ToolbarConfig.load(from: environment.preferences).pinned.count
    }
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in
      screen = CGPreflightScreenCaptureAccess()
      access = PrivacyPane.accessibilityTrusted
      posting = PrivacyPane.hasPostEventAccess(preferences: environment.preferences)
      login = SMAppService.mainApp.status
      redactionCount = SensitiveCategory.enabled(environment.preferences).count
      toolbarPinnedCount = ToolbarConfig.load(from: environment.preferences).pinned.count
    }
  }
  private var general: some View {
    let selectedLanguage = AppLanguage(rawValue: language) ?? .system
    return VStack(spacing: 0) {
      SettingsControl(tr("settings.appearance")) {
        Picker("", selection: $theme) {
          Text(tr("language.system")).tag("Auto")
          Text(tr("pin.light")).tag("Light")
          Text(tr("pin.dark")).tag("Dark")
        }.pickerStyle(.segmented).frame(width: 196).labelsHidden().accessibilityLabel(
          tr("settings.appearance"))
      }.onChange(of: theme) { environment.agent.windowsUI.theme() }
      Divider()
      SettingsControl(tr("settings.language")) {
        Picker(tr("settings.language"), selection: $language) {
          ForEach(AppLanguage.allCases, id: \.rawValue) { option in
            Text(option.displayName).tag(option.rawValue)
          }
        }.labelsHidden().fixedSize().accessibilityLabel(tr("settings.language"))
          .accessibilityValue(selectedLanguage.displayName)
      }.onChange(of: language) { environment.agent.windowsUI.languageChanged() }
      Divider()
      SettingsControl(tr("settings.launch_at_login")) {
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
          tr("settings.launch_at_login"))
      }
      Divider()
      SettingsControl(tr("settings.restore_pins_after_restart")) {
        Toggle("", isOn: $restorePins).toggleStyle(.switch).controlSize(.small).labelsHidden()
          .help(
            tr("settings.store_open_pins_including")
          )
          .onChange(of: restorePins) { environment.agent.pinManager.enableRestoration(restorePins) }
      }
      Divider()
      SettingsControl(tr("settings.clipboard_external_app_and")) {
        Button(tr("settings.configure")) { integrations = true }
          .sheet(isPresented: $integrations) {
            IntegrationSettings(preferences: environment.preferences)
              .defaultAppStorage(environment.preferences)
          }
      }
      Divider()
      SettingsControl(tr("settings.capture_toolbar")) {
        HStack(spacing: 10) {
          Text(
            tr("settings.pinned", toolbarPinnedCount)
          )
          .font(.system(size: 12))
          .foregroundStyle(.secondary)
          Button(tr("settings.customize")) { customizeToolbar = true }
            .sheet(isPresented: $customizeToolbar) {
              ToolbarSettingsSheet(prefs: environment.preferences) { saved in
                toolbarPinnedCount = saved.pinned.count
              }
            }
        }
      }
      if login == .requiresApproval {
        Divider()
        Button(tr("settings.open_login_items")) {
          SMAppService.openSystemSettingsLoginItems()
        }.settingsRow()
      }
    }.settingsCard()
  }
  private var exportSettings: some View {
    VStack(spacing: 7) {
      VStack(spacing: 0) {
        SettingsControl(tr("settings.format")) {
          Picker(tr("settings.format"), selection: $format) {
            ForEach(["PNG", "JPEG", "WEBP"], id: \.self) { Text($0).tag($0) }
          }.labelsHidden().fixedSize().accessibilityLabel(tr("settings.format"))
            .accessibilityValue(format)
        }
        if format == "WEBP" {
          Divider()
          SettingsControl(tr("settings.compression")) {
            let compression =
              mode == "LOSSY" ? tr("settings.lossy") : tr("settings.lossless")
            Picker(tr("settings.compression"), selection: $mode) {
              Text(tr("settings.lossless")).tag("LOSSLESS")
              Text(tr("settings.lossy")).tag("LOSSY")
            }.labelsHidden().fixedSize().accessibilityLabel(tr("settings.compression"))
              .accessibilityValue(compression)
          }
        }
        if format == "JPEG" || format == "WEBP" && mode == "LOSSY" {
          Divider()
          SettingsControl(tr("settings.quality") + " \(quality)") {
            Slider(
              value: Binding(get: { Double(quality) }, set: { quality = Int($0) }), in: 1...100,
              step: 1
            ) { Text(tr("settings.quality")) }.labelsHidden().frame(width: 260)
          }
        }
        Divider()
        FrameSettings()
        Divider()
        SettingsControl(tr("settings.folder")) {
          Button {
            #if QUAN_SANDBOX
              if let url = Export(environment: environment).revealOrChooseFolder(
                preferences: environment.preferences)
              {
                path = url.path
              }
            #else
              NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            #endif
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
          Button(tr("integration.choose_2")) {
            #if QUAN_SANDBOX
              if let url = Export.chooseFolder(
                startingAt: path, preferences: environment.preferences)
              {
                path = url.path
              }
            #else
              let p = NSOpenPanel()
              p.canChooseFiles = false
              p.canChooseDirectories = true
              p.canCreateDirectories = true
              if p.runModal() == .OK, let url = p.url {
                path = url.path
                environment.preferences.removeObject(forKey: "lastSaveDirectory")
              }
            #endif
          }
        }
      }.settingsCard()
      Text(
        tr("settings.choose_where_the_next")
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
        privacySectionHeader(tr("settings.system_permissions"))
        VStack(spacing: 0) {
          PrivacyPermissionRow(
            title: PrivacyPane.screen.section,
            subtitle: tr("settings.macos_combines_screen_and"),
            granted: screen
          ) {
            PrivacyPane.screen.open()
          }
          #if !QUAN_SANDBOX
            Divider()
            PrivacyPermissionRow(
              title: PrivacyPane.accessibility.section,
              subtitle: tr("settings.used_to_detect_windows"),
              granted: access
            ) {
              PrivacyPane.accessibility.open()
            }
          #endif
          Divider()
          PrivacyPermissionRow(
            title: tr("settings.post_scroll_events"),
            subtitle: tr("settings.used_to_auto_scroll"),
            granted: posting
          ) {
            if posting {
              PrivacyPane.accessibility.open()
            } else {
              posting = PrivacyPane.hasPostEventAccess(preferences: environment.preferences)
              if !posting {
                PrivacyPane.requestEventAccess(preferences: environment.preferences)
              }
            }
          }
        }
        .settingsCard(padding: 16)
      }

      VStack(alignment: .leading, spacing: 0) {
        privacySectionHeader(tr("settings.local_privacy_redaction"))
          .padding(.bottom, 6)
        VStack(spacing: 0) {
          HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
              Text(tr("settings.auto_redact_sensitive_info"))
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.primary)
              Text(SensitiveCategory.redactionSubtitle(enabledCount: redactionCount))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            SecondaryBorderedButton(
              title: tr("settings.configure_rules")
            ) {
              showRedactionRules = true
            }
            .fixedSize()
            .sheet(isPresented: $showRedactionRules) {
              RedactionRulesSheet(prefs: environment.preferences) { saved in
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
            tr("settings.ocr_runs_offline_on")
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
    let resolvedLanguage = AppLanguage.resolve(
      selection: AppLanguage(rawValue: language) ?? .system)
    let externalPrivacyURL = aboutInfo.resolvedPrivacyURL(languageCode: resolvedLanguage.rawValue)
    return VStack(spacing: 14) {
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
          title: aboutInfo.websiteURL != nil ? tr("settings.website") : tr("settings.repository"),
          subtitle: aboutInfo.homepageSubtitle,
          buttonTitle: tr("settings.open"),
          externalLink: true
        ) {
          NSWorkspace.shared.open(aboutInfo.homepageURL)
        }
        Divider()
        AboutActionRow(
          title: tr("settings.report_an_issue"),
          subtitle: aboutInfo.supportSubtitle,
          buttonTitle: tr("settings.open"),
          externalLink: true
        ) {
          NSWorkspace.shared.open(aboutInfo.supportURL)
        }
        Divider()
        AboutActionRow(
          title: tr("settings.privacy_policy"),
          subtitle: tr("settings.on_device_zero_upload"),
          buttonTitle: externalPrivacyURL != nil ? tr("settings.open") : tr("settings.view_policy"),
          externalLink: externalPrivacyURL != nil
        ) {
          if let externalPrivacyURL {
            NSWorkspace.shared.open(externalPrivacyURL)
          } else {
            activeAboutDocument = .privacy
          }
        }
        if aboutInfo.licenseText != nil {
          Divider()
          AboutActionRow(
            title: tr("settings.license"),
            subtitle: "MIT License",
            buttonTitle: tr("settings.view_license")
          ) {
            activeAboutDocument = .license
          }
        }
        if aboutInfo.webpLicenseText != nil {
          Divider()
          AboutActionRow(
            title: tr("settings.third_party_notices"),
            subtitle: "libwebp · BSD-3-Clause",
            buttonTitle: tr("settings.view_notices")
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
  let websiteURL: URL?
  let privacyPolicyURL: URL?
  let supportURL: URL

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
    self.websiteURL = Self.httpsURL(infoDictionary?["QPWebsiteURL"])
    self.privacyPolicyURL = Self.httpsURL(infoDictionary?["QPPrivacyPolicyURL"])
    self.supportURL = Self.httpsURL(infoDictionary?["QPSupportURL"]) ?? Self.issuesURL
  }

  var homepageURL: URL {
    websiteURL ?? Self.repositoryURL
  }

  var homepageSubtitle: String {
    if let websiteURL, let host = websiteURL.host, !host.isEmpty {
      let path = websiteURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
      return path.isEmpty ? host : "\(host)/\(path)"
    }
    return "github.com/hibobmaster/QuanPaste"
  }

  var supportSubtitle: String {
    if supportURL == Self.issuesURL { return "GitHub Issues" }
    return supportURL.host ?? tr("settings.support_page")
  }

  func resolvedPrivacyURL(languageCode: String) -> URL? {
    if let privacyPolicyURL { return privacyPolicyURL }
    guard let websiteURL else { return nil }
    let base = websiteURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    return URL(string: "\(base)/\(languageCode)/privacy.html")
  }

  var versionSummary: String {
    tr("settings.version") + version + " (Build " + build + ") · "
      + tr("settings.mit_license")
  }

  private static func httpsURL(_ raw: Any?) -> URL? {
    guard let text = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
      !text.isEmpty,
      let url = URL(string: text),
      url.scheme?.lowercased() == "https",
      let host = url.host, !host.isEmpty
    else { return nil }
    return url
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
  case privacy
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
    case .privacy:
      return tr("settings.privacy_policy_title")
    case .license:
      return tr("settings.quanpaste_license")
    case .thirdParty:
      return tr("settings.third_party_notices_2")
    }
  }

  private var subtitle: String {
    switch document {
    case .privacy:
      return tr("settings.on_device_zero_upload")
    case .license:
      return "MIT License"
    case .thirdParty:
      return tr("settings.quanpaste_includes_the_following")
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
          case .privacy:
            Text(tr("settings.privacy_policy_body"))
              .font(.system(size: 12.5))
              .lineSpacing(3)
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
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
        Button(tr("advanced.done")) { dismiss() }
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
              ? tr("settings.granted")
              : tr("settings.not_granted")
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
          Text(tr("settings.system_settings"))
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
        Text(tr("settings.grant_access"))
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
        ? tr("settings.system_settings")
        : tr("settings.grant_access")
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

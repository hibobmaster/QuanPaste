import AppKit

enum AutoScrollAccess: Equatable, Sendable {
  case granted
  case missingAccessibility
  case needsPostEventRelaunch
}

enum PrivacyPane: String, Sendable {
  case screen = "Privacy_ScreenCapture"
  case accessibility = "Privacy_Accessibility"

  var url: URL {
    URL(string: "x-apple.systempreferences:com.apple.preference.security?" + rawValue)!
  }

  var section: String {
    switch self {
    case .screen: return tr("屏幕与系统音频录制", "螢幕與系統音訊錄製", "Screen & System Audio Recording")
    case .accessibility:
      if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
        return tr("设备控制和数据访问", "裝置控制和資料取用", "Device Control and Data Access")
      }
      return tr("辅助功能", "輔助使用", "Accessibility")
    }
  }

  @MainActor func open() {
    if !NSWorkspace.shared.open(url) {
      alert(
        tr(
          "请打开「系统设置」→「隐私与安全性」→「\(section)」。",
          "請打開「系統設定」→「隱私權與安全性」→「\(section)」。",
          "Go to System Settings → Privacy & Security → \(section)."))
    }
  }

  @MainActor func prompt() {
    let dialog = NSAlert()
    switch self {
    case .screen:
      dialog.messageText = tr("截图和取色需要屏幕录制权限", "截圖和取色需要螢幕錄製權限", "Screen recording access required")
      dialog.informativeText = tr(
        "请在「\(section)」中开启 QuanPaste，然后重新启动应用。",
        "請在「\(section)」中開啟 QuanPaste，然後重新啟動 App。",
        "To capture screenshots and pick colors, enable QuanPaste in \(section), then relaunch the app."
      )
    case .accessibility:
      dialog.messageText = tr(
        "允许识别控件和自动滚动？", "允許辨識控制項和自動捲動？", "Enable control selection and automatic scrolling?")
      dialog.informativeText = tr(
        "在「\(section)」中开启 QuanPaste，若未列出可点按「+」添加。自动滚动还需允许发送事件。也可以手动框选并滚动。",
        "在「\(section)」中開啟 QuanPaste，若未列出可點按「+」加入。自動捲動還需允許傳送事件，也可以手動框選並捲動。",
        "Enable QuanPaste in \(section). If missing, click + to add it. Automatic scrolling also needs event access. You can always select and scroll manually."
      )
    }
    dialog.addButton(withTitle: tr("打开系统设置", "打開系統設定", "Open System Settings"))
    dialog.addButton(withTitle: tr("稍后", "稍後", "Not Now")).keyEquivalent = "\u{1b}"
    NSApp.activate(ignoringOtherApps: true)
    if dialog.runModal() == .alertFirstButtonReturn { open() }
  }

  @MainActor private static var postEventProbeGranted = false

  /// `CGPreflightPostEventAccess()` can remain stuck returning `false` in-process after
  /// `CGRequestPostEventAccess()` has been called, even once Accessibility / Device Control
  /// and Data Access is granted. When `AXIsProcessTrusted()` is true, probe WindowServer
  /// live with a transient active `CGEventTap` (which checks `kTCCServicePostEvent` in `tccd`
  /// without relying on the stale preflight cache).
  @MainActor static func hasPostEventAccess() -> Bool {
    if CGPreflightPostEventAccess() {
      postEventProbeGranted = true
      return true
    }
    guard AXIsProcessTrusted() else {
      postEventProbeGranted = false
      return false
    }
    if postEventProbeGranted { return true }
    let mask = CGEventMask(1) << CGEventType.scrollWheel.rawValue
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask,
        callback: { _, _, event, _ in Unmanaged.passUnretained(event) },
        userInfo: nil)
    else { return false }
    CFMachPortInvalidate(tap)
    postEventProbeGranted = true
    return true
  }

  @MainActor static func autoScrollAccess() -> AutoScrollAccess {
    guard AXIsProcessTrusted() else {
      postEventProbeGranted = false
      return .missingAccessibility
    }
    return hasPostEventAccess() ? .granted : .needsPostEventRelaunch
  }

  @MainActor static func hasAutoScrollAccess() -> Bool {
    autoScrollAccess() == .granted
  }

  @MainActor
  @discardableResult
  static func promptAutoScrollAccess(_ access: AutoScrollAccess? = nil) -> Bool {
    let access = access ?? autoScrollAccess()
    guard access != .granted else { return false }
    let section = PrivacyPane.accessibility.section
    let dialog = NSAlert()
    switch access {
    case .granted:
      return false
    case .missingAccessibility:
      dialog.messageText = tr(
        "自动滚动需要「\(section)」权限",
        "自動捲動需要「\(section)」權限",
        "\(section) permission required for Auto-scroll")
      dialog.informativeText = tr(
        "请在「系统设置」→「隐私与安全性」→「\(section)」中开启 QuanPaste，以允许自动发送滚动事件。若未列出可点按「+」添加。授权后再次点击「自动」即可，也可以继续手动滚动。",
        "請在「系統設定」→「隱私權與安全性」→「\(section)」中開啟 QuanPaste，以允許自動傳送捲動事件。若未列出可點按「+」加入。授權後再次點按「自動」即可，也可以繼續手動捲動。",
        "Enable QuanPaste in System Settings → Privacy & Security → \(section) to allow automatic scrolling. If missing, click + to add it. Click Auto again after granting access, or continue scrolling manually.")
      dialog.addButton(withTitle: tr("打开系统设置", "打開系統設定", "Open System Settings"))
      dialog.addButton(withTitle: tr("继续手动", "繼續手動", "Keep Manual")).keyEquivalent = "\u{1b}"
      NSApp.activate(ignoringOtherApps: true)
      guard dialog.runModal() == .alertFirstButtonReturn else { return false }
      PrivacyPane.accessibility.open()
      return true
    case .needsPostEventRelaunch:
      dialog.messageText = tr(
        "需要重新启动以启用自动滚动",
        "需要重新啟動以啟用自動捲動",
        "Relaunch required for Auto-scroll")
      dialog.informativeText = tr(
        "「\(section)」已开启，但当前进程尚未获得发送滚动事件权限。请重新启动 QuanPaste 使权限生效，或继续手动滚动。",
        "「\(section)」已開啟，但目前程序尚未取得傳送捲動事件權限。請重新啟動 QuanPaste 使權限生效，或繼續手動捲動。",
        "\(section) is enabled, but macOS has not applied scroll-event access to this running process yet. Relaunch QuanPaste to apply it, or continue scrolling manually.")
      dialog.addButton(withTitle: tr("重新启动 QuanPaste", "重新啟動 QuanPaste", "Relaunch QuanPaste"))
      dialog.addButton(withTitle: tr("打开系统设置", "打開系統設定", "Open System Settings"))
      dialog.addButton(withTitle: tr("继续手动", "繼續手動", "Keep Manual")).keyEquivalent = "\u{1b}"
      NSApp.activate(ignoringOtherApps: true)
      switch dialog.runModal() {
      case .alertFirstButtonReturn:
        app.channel = nil
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
          Task { @MainActor in
            NSApp.terminate(nil)
          }
        }
        return true
      case .alertSecondButtonReturn:
        PrivacyPane.accessibility.open()
        return true
      default:
        return false
      }
    }
  }
}

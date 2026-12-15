import AppKit

enum PrivacyPane: String {
  case screen = "Privacy_ScreenCapture"
  case accessibility = "Privacy_Accessibility"

  var url: URL {
    URL(string: "x-apple.systempreferences:com.apple.preference.security?" + rawValue)!
  }

  var section: String {
    switch self {
    case .screen: return tr("屏幕与系统音频录制", "螢幕與系統音訊錄製", "Screen & System Audio Recording")
    case .accessibility: return tr("辅助功能", "輔助使用", "Accessibility")
    }
  }

  func open() {
    if !NSWorkspace.shared.open(url) {
      alert(
        tr(
          "请打开「系统设置」→「隐私与安全性」→「\(section)」。",
          "請打開「系統設定」→「隱私權與安全性」→「\(section)」。",
          "Go to System Settings → Privacy & Security → \(section)."))
    }
  }

  func prompt() {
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
        "在「辅助功能」中开启 QuanPaste，若未列出可点按「+」添加。自动滚动还需允许发送事件。也可以手动框选并滚动。",
        "在「輔助使用」中開啟 QuanPaste，若未列出可點按「+」加入。自動捲動還需允許傳送事件，也可以手動框選並捲動。",
        "Enable QuanPaste in Accessibility. If missing, click + to add it. Automatic scrolling also needs event access. You can always select and scroll manually."
      )
    }
    dialog.addButton(withTitle: tr("打开系统设置", "打開系統設定", "Open System Settings"))
    dialog.addButton(withTitle: tr("稍后", "稍後", "Not Now")).keyEquivalent = "\u{1b}"
    NSApp.activate(ignoringOtherApps: true)
    if dialog.runModal() == .alertFirstButtonReturn { open() }
  }
}

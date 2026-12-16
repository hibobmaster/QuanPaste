import SwiftUI
import UniformTypeIdentifiers

struct ShortcutTarget: Sendable {
  var bundle = ""
  var paths: [String] = []

  static var current: Self {
    let front = NSWorkspace.shared.frontmostApplication
    return Self(
      bundle: front?.bundleIdentifier ?? "",
      paths: [front?.bundleURL?.path, front?.executableURL?.path, front?.localizedName].compactMap {
        $0
      })
  }

  func matches(_ rules: [String]) -> Bool {
    let names = ([bundle] + paths).filter { !$0.isEmpty }.map { $0.lowercased() }
    return rules.contains { pattern in
      let rule = pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      guard !rule.isEmpty else { return false }
      if !rule.contains("*") && !rule.contains("?") { return names.contains { $0.contains(rule) } }
      // Match substrings and glob wildcards, treating every other path character literally.
      let pattern = Array("*" + rule + "*")
      return names.contains { name in
        let text = Array(name)
        var i = 0
        var j = 0
        var star = -1
        var start = 0
        while i < text.count {
          if j < pattern.count && pattern[j] == "*" {
            star = j
            start = i
            j += 1
          } else if j < pattern.count && (pattern[j] == "?" || pattern[j] == text[i]) {
            i += 1
            j += 1
          } else if star >= 0 {
            start += 1
            i = start
            j = star + 1
          } else {
            return false
          }
        }
        return pattern.dropFirst(j).allSatisfy { $0 == "*" }
      }
    }
  }
}

struct CaptureRecipe: Codable, Identifiable, Equatable, Sendable {
  enum Source: String, CaseIterable, Codable, Sendable {
    case region, previous, active, sized, display
    var title: String {
      switch self {
      case .region: return tr("手动框选", "手動框選", "Select region")
      case .previous: return ShortcutAction.previous.name
      case .active: return ShortcutAction.active.name
      case .sized: return tr("居中固定尺寸", "置中固定尺寸", "Centered size")
      case .display: return tr("指针所在屏幕", "游標所在螢幕", "Screen under pointer")
      }
    }
  }
  var id = UUID()
  var name = ""
  var key = "OFF"
  var source = Source.region
  var width = 640
  var height = 480
  var delay = 0
  var command = "editor.move"
  static var commands: [CaptureTool] {
    CaptureTool.all.filter {
      switch $0.action {
      case .undo, .redo, .cancel, .region: return false
      default: return true
      }
    }
  }
  var valid: Bool {
    !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (0...600).contains(delay)
      && (source != .sized || ((1...65535).contains(width) && (1...65535).contains(height)))
      && Self.commands.contains { $0.binding.id == command }
  }
  @MainActor func run() {
    guard valid, app.panels.isEmpty, !app.busy, app.scrolling == nil, app.interactive == nil else {
      return
    }
    let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
    func launch() {
      guard !app.busy, app.panels.isEmpty, app.interactive == nil, app.scrolling == nil else {
        return
      }
      let start: CaptureSession.Start
      switch source {
      case .region, .display: start = .normal
      case .active:
        guard let pid, pid == NSWorkspace.shared.frontmostApplication?.processIdentifier else {
          NSSound.beep()
          return
        }
        start = .active(pid)
      case .previous: start = .previous
      case .sized: start = .sized(CGSize(width: width, height: height))
      }
      app.begin(start, recipe: self)
    }
    if delay > 0 {
      app.captureSession.schedule(delay, status: app.status, run: launch)
    } else {
      launch()
    }
  }
}

extension Editor {
  @discardableResult func runRecipe() -> Bool {
    guard let recipe else { return false }
    // Never substitute hover (potentially a full display) for a missing target.
    guard let selection, !selection.isEmpty,
      let i = CaptureTool.all.firstIndex(where: { $0.binding.id == recipe.command }), recipe.valid
    else {
      NSSound.beep()
      return true
    }
    self.recipe = nil
    if CaptureTool.all[i].action == .recognize {
      app.afterSelection = .ocr
      return performSelectionAction()
    }
    performTool(i)
    return true
  }
}

struct RecipeForm: View {
  @State var recipe: CaptureRecipe
  var save: (CaptureRecipe) -> Void
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(tr("自定义截图动作", "自訂截圖動作", "Custom capture action")).font(.headline)
      Form {
        TextField(tr("动作名称", "動作名稱", "Action name"), text: $recipe.name)
        Picker(tr("截图范围", "截圖範圍", "Capture"), selection: $recipe.source) {
          ForEach(CaptureRecipe.Source.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        if recipe.source == .sized {
          HStack {
            TextField(tr("宽", "寬", "Width"), value: $recipe.width, format: .number.grouping(.never))
            TextField(tr("高", "高", "Height"), value: $recipe.height, format: .number.grouping(.never))
            Text("px")
          }
        }
        TextField(tr("延时（秒）", "延時（秒）", "Delay (seconds)"), value: $recipe.delay, format: .number)
        Picker(tr("选区确定后", "選取範圍確定後", "Then"), selection: $recipe.command) {
          ForEach(CaptureRecipe.commands, id: \.binding.id) { item in
            Text(item.tool == .move ? tr("进入编辑器", "進入編輯器", "Open editor") : item.title).tag(
              item.binding.id)
          }
        }
      }
      Text(
        tr(
          "延时 0–600 秒。选择输出动作后，确定范围即执行。新动作保存后可录制热键。",
          "延時 0–600 秒。選擇輸出動作後，確定範圍即執行。新動作儲存後可錄製快速鍵。",
          "Delay 0–600 seconds. Output runs as soon as the region is set. Record a hotkey after saving."
        )
      ).settingsNote()
      HStack {
        Spacer()
        Button(tr("取消", "取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(tr("保存", "儲存", "Save")) {
          save(recipe)
          dismiss()
        }.disabled(!recipe.valid).keyboardShortcut(.defaultAction)
      }
    }.padding(20).frame(width: 420)
  }
}

struct ShortcutRow: Identifiable {
  let id: String
  let index: Int
  let name: String
  let icon: String
}

struct ShortcutRuleForm: View {
  let row: ShortcutRow
  @State var rules: String
  var save: ([String]) -> Void
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(tr("忽略应用", "忽略 App", "Exclude applications") + " · " + row.name).font(.headline)
      Text(
        tr(
          "每行一条。按名称、路径或应用 ID 片段匹配，忽略大小写。* 匹配任意长度，? 匹配一个字符。留空清除。",
          "每行一條。依名稱、路徑或 App ID 片段比對，忽略大小寫。* 比對任意長度，? 比對單一字元。留空即清除。",
          "One per line. Match part of a name, path or bundle ID, ignoring case. * matches any text and ? one character. Leave empty to clear."
        )
      ).settingsNote()
      TextEditor(text: $rules).font(.body.monospaced()).frame(height: 115).border(
        .secondary.opacity(0.4))
      HStack {
        Button(tr("选择应用…", "選擇 App…", "Choose app…")) {
          let panel = NSOpenPanel()
          panel.allowedContentTypes = [.applicationBundle]
          if panel.runModal() == .OK, let path = panel.url?.path {
            rules += (rules.isEmpty ? "" : "\n") + path
          }
        }
        Spacer()
        Button(tr("取消", "取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(tr("保存", "儲存", "Save")) {
          save(
            rules.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
              .filter { !$0.isEmpty })
          dismiss()
        }.keyboardShortcut(.defaultAction)
      }
    }.padding(20).frame(width: 440)
  }
}

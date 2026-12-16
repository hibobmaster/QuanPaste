package import Foundation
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

package struct CaptureRecipe: Codable, Identifiable, Equatable, Sendable {
  package enum Source: String, CaseIterable, Codable, Sendable {
    case region, previous, active, sized, display
    var title: String {
      switch self {
      case .region: return tr("recipe.select_region")
      case .previous: return ShortcutAction.previous.name
      case .active: return ShortcutAction.active.name
      case .sized: return tr("recipe.centered_size")
      case .display: return tr("recipe.screen_under_pointer")
      }
    }
  }
  package var id = UUID()
  package var name = ""
  package var key = "OFF"
  package var source = Source.region
  package var width = 640
  package var height = 480
  package var delay = 0
  package var command = "editor.move"
  package init(
    id: UUID = UUID(), name: String = "", key: String = "OFF", source: Source = .region,
    width: Int = 640, height: Int = 480, delay: Int = 0, command: String = "editor.move"
  ) {
    self.id = id
    self.name = name
    self.key = key
    self.source = source
    self.width = width
    self.height = height
    self.delay = delay
    self.command = command
  }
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
  @MainActor package func run(environment: AppEnvironment = .current) {
    let app = environment.agent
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
      environment.agent.afterSelection = .ocr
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
      Text(tr("recipe.custom_capture_action")).font(.headline)
      Form {
        TextField(tr("recipe.action_name"), text: $recipe.name)
        Picker(tr("recipe.capture"), selection: $recipe.source) {
          ForEach(CaptureRecipe.Source.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        if recipe.source == .sized {
          HStack {
            TextField(tr("recipe.width"), value: $recipe.width, format: .number.grouping(.never))
            TextField(tr("recipe.height"), value: $recipe.height, format: .number.grouping(.never))
            Text("px")
          }
        }
        TextField(tr("recipe.delay_seconds"), value: $recipe.delay, format: .number)
        Picker(tr("recipe.then"), selection: $recipe.command) {
          ForEach(CaptureRecipe.commands, id: \.binding.id) { item in
            Text(item.tool == .move ? tr("recipe.open_editor") : item.title).tag(
              item.binding.id)
          }
        }
      }
      Text(
        tr("recipe.delay_0_600_seconds")
      ).settingsNote()
      HStack {
        Spacer()
        Button(tr("recipe.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(tr("recipe.save")) {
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
      Text(tr("recipe.exclude_applications") + " · " + row.name).font(.headline)
      Text(
        tr("recipe.one_per_line_match")
      ).settingsNote()
      TextEditor(text: $rules).font(.body.monospaced()).frame(height: 115).border(
        .secondary.opacity(0.4))
      HStack {
        Button(tr("recipe.choose_app")) {
          let panel = NSOpenPanel()
          panel.allowedContentTypes = [.applicationBundle]
          if panel.runModal() == .OK, let path = panel.url?.path {
            rules += (rules.isEmpty ? "" : "\n") + path
          }
        }
        Spacer()
        Button(tr("recipe.cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(tr("recipe.save")) {
          save(
            rules.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
              .filter { !$0.isEmpty })
          dismiss()
        }.keyboardShortcut(.defaultAction)
      }
    }.padding(20).frame(width: 440)
  }
}

import Carbon
import SwiftUI

enum ShortcutAction: Int, CaseIterable {
  case capture, pin, toggle, color, history
  var name: String {
    (zh
      ? ["截图", "贴图", "隐藏 / 显示贴图", "取色", "历史记录"]
      : ["Capture", "Pin clipboard", "Toggle pins", "Pick color", "History"])[rawValue]
  }
  var icon: String { ["viewfinder", "pin", "eye", "eyedropper", "clock"][rawValue] }
}

struct Shortcut {
  static let names =
    Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789").map(String.init) + (1...12).map { "F\($0)" }
  static let codes: [UInt32] = [
    0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6,
    29, 18, 19, 20, 21, 23, 22, 26, 28, 25, 122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
  ]
  static let mods: [(NSEvent.ModifierFlags, String, String, Int)] = [
    (.control, "CTRL", "⌃", controlKey), (.option, "OPT", "⌥", optionKey),
    (.shift, "SHIFT", "⇧", shiftKey), (.command, "CMD", "⌘", cmdKey),
  ]
  let value: String
  var parts: [String] {
    value.count == 1 ? ["OPT", value] : value.components(separatedBy: "+")
  }
  var caps: [String] { parts.map { part in Self.mods.first { $0.1 == part }?.2 ?? part } }
  var mask: UInt32 { Self.mods.filter { parts.contains($0.1) }.reduce(0) { $0 | UInt32($1.3) } }
  static func recorded(_ code: UInt16, _ flags: NSEvent.ModifierFlags) -> String? {
    guard let i = codes.firstIndex(of: UInt32(code)) else { return nil }
    let prefix = mods.filter { flags.contains($0.0) }.map { $0.1 }
    guard i >= 36 || prefix.contains(where: { $0 != "SHIFT" }) else { return nil }
    return validKeys((prefix + [names[i]]).joined(separator: "+") + ",OFF,OFF,OFF,OFF")?.first
  }
}

final class HotKeyManager: ObservableObject {
  @Published var values = defaultKeys
  @Published var errors = [Int: String]()
  var recording: ((String) -> Void)?
  private var active = [String: UInt32]()
  private var next: UInt32 = 0
  private var refs = [UInt32: EventHotKeyRef]()
  var count: Int { active.count }
  var register: ((String, UInt32) -> Bool)?
  var unregister: ((UInt32) -> Void)?
  func start() {
    values =
      validKeys((defaults.stringArray(forKey: "keys") ?? []).joined(separator: ",")) ?? defaultKeys
    for (i, k) in values.enumerated() where k != "OFF" {
      if !add(k) { errors[i] = failed }
    }
    menu()
  }
  private var failed: String { tr("注册失败，请尝试其他组合", "Registration failed. Try another shortcut.") }
  private func add(_ k: String) -> Bool {
    next += 1
    if let register {
      guard register(k, next) else { return false }
    } else {
      let key = Shortcut(value: k)
      guard let idx = Shortcut.names.firstIndex(of: key.parts.last!) else { return false }
      var ref: EventHotKeyRef?
      guard
        RegisterEventHotKey(
          Shortcut.codes[idx], key.mask, EventHotKeyID(signature: 0x5150_4153, id: next),
          GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref) == noErr, let ref
      else { return false }
      refs[next] = ref
    }
    active[k] = next
    return true
  }
  private func remove(_ k: String) {
    guard let token = active.removeValue(forKey: k) else { return }
    if let ref = refs.removeValue(forKey: token) { UnregisterEventHotKey(ref) }
    unregister?(token)
  }
  func pressed(_ token: UInt32) {
    guard let k = active.first(where: { $0.value == token })?.key, let i = values.firstIndex(of: k)
    else { return }
    if let recording { recording(k) } else { app.action(i) }
  }
  func set(_ k: String, at i: Int) {
    if k != "OFF", let j = values.firstIndex(of: k), j != i {
      errors[i] = tr("已用于", "Already assigned to") + " · " + ShortcutAction(rawValue: j)!.name
      return
    }
    var new = values
    new[i] = k
    apply(new, only: i)
  }
  func apply(_ proposed: [String], only: Int? = nil, prefs: UserDefaults = defaults) {
    guard let new = validKeys(proposed.joined(separator: ",")) else { return }
    let old = Set(active.keys)
    for (i, k) in new.enumerated()
    where (only == nil || only == i) && k != "OFF" && active[k] == nil {
      if !add(k) {
        Set(active.keys).subtracting(old).forEach(remove)
        errors[i] = Shortcut(value: k).caps.joined() + " · " + failed
        return
      }
    }
    old.subtracting(new).forEach(remove)
    values = new
    errors = errors.filter { new[$0.key] != "OFF" && active[new[$0.key]] == nil }
    prefs.set(new, forKey: "keys")
    if register == nil { menu() }
  }
  private func menu() {
    for a in ShortcutAction.allCases {
      let k = values[a.rawValue]
      let label =
        k == "OFF"
        ? tr("已停用", "Off") : (active[k] == nil ? "⚠ " : "") + Shortcut(value: k).caps.joined()
      app.status.menu?.item(withTag: a.rawValue)?.title = a.name + "    " + label
    }
  }
}

struct ShortcutSettings: View {
  @ObservedObject var manager = app.hotkeys
  @State private var index: Int?
  @State private var flags = ""
  @State private var monitor: Any?
  func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    manager.recording = nil
    index = nil
    flags = ""
  }
  func record(_ i: Int) {
    stop()
    index = i
    manager.errors[i] = nil
    manager.recording = { k in
      stop()
      manager.set(k, at: i)
    }
    monitor = NSEvent.addLocalMonitorForEvents(matching: [
      .keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown,
    ]) { e in
      if e.type == .flagsChanged {
        flags = Shortcut.mods.filter { e.modifierFlags.contains($0.0) }.map { $0.2 }.joined()
        return e
      }
      guard e.type == .keyDown else {
        stop()
        return e
      }
      if e.keyCode == 53 {
        stop()
      } else if let k = Shortcut.recorded(e.keyCode, e.modifierFlags) {
        manager.recording?(k)
      } else {
        manager.errors[i] = tr("请使用组合键或 F1–F12", "Use a combination or F1–F12")
      }
      return nil
    }
  }
  var body: some View {
    Section {
      ForEach(ShortcutAction.allCases, id: \.rawValue) { a in
        let i = a.rawValue
        let k = manager.values[i]
        VStack(alignment: .leading) {
          HStack {
            Label(a.name, systemImage: a.icon)
            Spacer()
            Button {
              record(i)
            } label: {
              HStack(spacing: 4) {
                if index == i {
                  Text(flags.isEmpty ? tr("请按下快捷键", "Press shortcut…") : flags).foregroundStyle(
                    Color.accentColor)
                } else if k == "OFF" {
                  Text(tr("已停用", "Off")).foregroundStyle(.secondary)
                } else {
                  ForEach(Shortcut(value: k).caps, id: \.self) { cap in
                    Text(cap).fontWeight(.medium).padding(.horizontal, 5).frame(
                      minWidth: 25, minHeight: 24
                    )
                    .background(.background, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(.secondary.opacity(0.25)))
                  }
                }
              }.padding(4).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(a.name + " " + k)
            Menu {
              Button(tr("清除", "Clear")) { manager.set("OFF", at: i) }
              Button(tr("恢复默认", "Restore default")) { manager.set(defaultKeys[i], at: i) }
            } label: {
              Image(systemName: "chevron.down")
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
          }
          if let error = manager.errors[i] { Text(error).font(.caption).foregroundStyle(.red) }
        }
      }
    } header: {
      Text(tr("点击按键录制全局快捷键，Esc 取消", "Click a shortcut to record it. Esc cancels."))
    } footer: {
      Text(
        tr(
          "字母或数字需配合 ⌘、⌥ 或 ⌃，可加 ⇧。F1–F12 可单独使用。",
          "Use ⌘, ⌥ or ⌃ with letters or digits, optionally adding ⇧. F1–F12 can be used alone."))
    }
    .onDisappear { stop() }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
      stop()
    }
    HStack {
      Menu(tr("快捷键预设", "Presets")) {
        Button("F1 / F3") { manager.apply(["F1", "F3", "H", "C", "R"]) }
      }.fixedSize()
      Spacer()
      Button(tr("恢复默认", "Restore defaults")) { manager.apply(defaultKeys) }
    }
  }
}

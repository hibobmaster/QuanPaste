import Carbon
import Combine
import OSLog
import SwiftUI

struct Shortcut: Sendable {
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

@MainActor package final class HotKeyManager: ObservableObject {
  @Published var values = ActionRegistry.baseline
  @Published var errors = [Int: String]()
  var recording: ((String) -> Void)?
  private var active = [String: UInt32]()
  private var next: UInt32 = 0
  private var refs = [UInt32: EventHotKeyRef]()
  package var count: Int { active.count }
  #if QUAN_SANDBOX_TEST
    func testToken(for key: String) -> UInt32? { active[key] }
  #endif
  var register: ((String, UInt32) -> Bool)?
  var unregister: ((UInt32) -> Void)?
  private var activation: (any NSObjectProtocol)?
  private var suspended = false
  @Published private(set) var recipes = [CaptureRecipe]()
  @Published private(set) var rules = [String: [String]]()
  var keys: [String] { values + recipes.map(\.key) }
  var rows: [ShortcutRow] {
    ShortcutAction.allCases.map {
      ShortcutRow(id: $0.id, index: $0.rawValue, name: $0.name, icon: $0.icon)
    }
      + recipes.enumerated().map {
        ShortcutRow(
          id: $1.id.uuidString, index: values.count + $0, name: $1.name,
          icon: "rectangle.dashed.badge.record")
      }
  }
  private let environment: AppEnvironment
  private var target = ShortcutTarget()
  private var prefs: UserDefaults
  init(environment: AppEnvironment = .current) {
    self.environment = environment
    self.prefs = environment.preferences
  }
  func load(_ preferences: UserDefaults) {
    prefs = preferences
    values = ActionRegistry.load(prefs)
    var seen = Set<UUID>()
    var used = Set(values)
    let saved =
      prefs.data(forKey: "captureRecipes").flatMap {
        try? JSONDecoder().decode([CaptureRecipe].self, from: $0)
      } ?? []
    recipes = saved.compactMap { record in
      guard record.valid, seen.insert(record.id).inserted else { return nil }
      var value = record
      value.key = validKeys(record.key + ",OFF,OFF,OFF,OFF")?.first ?? "OFF"
      if !used.insert(value.key).inserted { value.key = "OFF" }
      return value
    }
    rules = prefs.dictionary(forKey: "hotkeyRules") as? [String: [String]] ?? [:]
  }
  private func persistRecipes() {
    prefs.set(try? JSONEncoder().encode(recipes), forKey: "captureRecipes")
  }
  func saveRecipe(_ value: CaptureRecipe) {
    guard value.valid else { return }
    var recipe = value
    recipe.name = String(recipe.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
    if let i = recipes.firstIndex(where: { $0.id == recipe.id }) {
      recipe.key = recipes[i].key
      recipes[i] = recipe
    } else {
      recipe.key = "OFF"
      recipes.append(recipe)
    }
    persistRecipes()
  }
  func deleteRecipe(_ id: UUID) {
    guard let i = recipes.firstIndex(where: { $0.id == id }) else { return }
    remove(recipes[i].key)
    recipes.remove(at: i)
    persistRecipes()
    errors = errors.filter { $0.key < values.count }
    setRules([], for: id.uuidString)
  }
  func setRules(_ list: [String], for id: String) {
    rules[id] = list.isEmpty ? nil : list
    prefs.set(rules, forKey: "hotkeyRules")
    excluded(suspended)
  }
  func start() {
    load(environment.preferences)
    ActionRegistry.save(values, environment.preferences)
    activation = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.checkFrontmost() }
    }
    checkFrontmost()
  }
  func checkFrontmost(_ front: ShortcutTarget = .current) {
    target = front
    excluded((prefs.stringArray(forKey: "excludedApps") ?? []).contains(front.bundle))
  }
  func blocked(_ row: ShortcutRow) -> Bool {
    suspended || target.matches(rules[row.id] ?? [])
  }
  func excluded(_ skip: Bool) {
    suspended = skip
    let bindings = keys
    let desired = rows.filter { !blocked($0) && bindings[$0.index] != "OFF" }
    let keep = Set(desired.map { bindings[$0.index] })
    for key in Set(active.keys).subtracting(keep) { remove(key) }
    for row in desired {
      let key = bindings[row.index]
      if active[key] == nil { errors[row.index] = add(key) ? nil : failed }
    }
    if register == nil { menu() }
  }
  private var failed: String {
    tr("shortcuts.registration_failed_try_another")
  }
  private func add(_ k: String) -> Bool {
    next += 1
    if let register {
      guard register(k, next) else { return false }
    } else {
      let key = Shortcut(value: k)
      guard let idx = Shortcut.names.firstIndex(of: key.parts.last!) else { return false }
      var ref: EventHotKeyRef?
      let status = RegisterEventHotKey(
        Shortcut.codes[idx], key.mask, EventHotKeyID(signature: 0x5150_4153, id: next),
        GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref)
      guard status == noErr, let ref else {
        Log.shortcuts.warning("Failed to register hotkey: status=\(status, privacy: .public)")
        return false
      }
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
    guard let k = active.first(where: { $0.value == token })?.key else { return }
    if let recording {
      recording(k)
      return
    }
    Task { @MainActor [weak self] in
      guard let self else { return }
      if register == nil { checkFrontmost() }
      guard active[k] == token, let i = keys.firstIndex(of: k), !blocked(rows[i]) else { return }
      if let action = ShortcutAction(rawValue: i) {
        ActionRegistry.run(action)
      } else {
        recipes[i - values.count].run()
      }
    }
  }
  func set(_ key: String, at i: Int) {
    guard keys.indices.contains(i), let k = validKeys(key + ",OFF,OFF,OFF,OFF")?.first else {
      return
    }
    var proposed = keys
    proposed[i] = k
    apply(proposed, only: i, prefs: prefs)
  }
  func apply(_ proposed: [String], only: Int? = nil, prefs: UserDefaults? = nil) {
    let prefs = prefs ?? environment.preferences
    let list =
      proposed.count == defaultKeys.count || proposed.count == values.count
      ? proposed + keys.dropFirst(proposed.count) : proposed
    let rows = rows
    guard list.count == rows.count else { return }
    var new = [String]()
    for (i, key) in list.enumerated() {
      guard let k = validKeys(key + ",OFF,OFF,OFF,OFF")?.first else { return }
      if k != "OFF", let j = new.firstIndex(of: k) {
        let conflict = only == j ? i : j
        errors[only ?? i] = tr("shortcuts.already_assigned_to") + " · " + rows[conflict].name
        return
      }
      new.append(k)
    }
    let old = Set(active.keys)
    var keep = Set<String>()
    for (i, k) in new.enumerated() where k != "OFF" && !blocked(rows[i]) {
      keep.insert(k)
      if active[k] == nil && (only == nil || only == i) && !add(k) {
        Set(active.keys).subtracting(old).forEach(remove)
        errors[i] = Shortcut(value: k).caps.joined() + " · " + failed
        return
      }
    }
    old.subtracting(keep).forEach(remove)
    self.prefs = prefs
    values = Array(new.prefix(values.count))
    for i in recipes.indices where recipes[i].key != new[i + values.count] {
      recipes[i].key = new[i + values.count]
    }
    errors = errors.filter {
      new.indices.contains($0.key) && keep.contains(new[$0.key]) && active[new[$0.key]] == nil
    }
    ActionRegistry.save(values, prefs)
    persistRecipes()
    if register == nil { menu() }
  }
  private func menu() {
    for a in ShortcutAction.allCases where a.rawValue < 5 {
      let k = values[a.rawValue]
      let label =
        k == "OFF"
        ? tr("shortcuts.off")
        : (active[k] == nil && !blocked(rows[a.rawValue]) ? "⚠ " : "")
          + Shortcut(value: k).caps.joined()
      environment.agent.statusMenu?.item(withTag: a.rawValue)?.title = a.name + "    " + label
    }
  }
}

struct ShortcutSettings: View {
  let environment: AppEnvironment
  @ObservedObject var manager: HotKeyManager
  init(environment: AppEnvironment = .current) {
    self.environment = environment
    _manager = ObservedObject(wrappedValue: environment.agent.hotkeys)
  }
  @State private var index: Int?
  @State private var menuHover: Int?
  @State private var hovered: Int?
  @State private var flags = ""
  @State private var monitor: Any?
  @State private var more = false
  @State private var editing: CaptureRecipe?
  @State private var filtering: ShortcutRow?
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
        manager.errors[i] = tr("shortcuts.use_a_combination_or")
      }
      return nil
    }
  }
  var body: some View {
    VStack(spacing: 14) {
      VStack(spacing: 7) {
        ScrollView {
          VStack(spacing: 0) {
            ForEach(manager.rows) { a in
              let i = a.index
              let k = manager.keys[i]
              if i > 0 { Divider() }
              VStack(alignment: .leading) {
                HStack {
                  Image(systemName: a.icon).foregroundStyle(.secondary).frame(width: 20, height: 20)
                  Text(a.name).lineLimit(1).help(a.name)
                  if manager.rules[a.id] != nil {
                    Image(systemName: "line.3.horizontal.decrease.circle").foregroundStyle(
                      .secondary)
                  }
                  Spacer(minLength: 16)
                  Button {
                    record(i)
                  } label: {
                    HStack(spacing: 4) {
                      if index == i {
                        Text(flags.isEmpty ? tr("shortcuts.press_shortcut") : flags)
                          .foregroundStyle(
                            Color.accentColor)
                      } else if k == "OFF" {
                        Text(tr("shortcuts.off")).foregroundStyle(.secondary)
                      } else {
                        ForEach(Shortcut(value: k).caps, id: \.self) { cap in
                          Text(cap).fontWeight(.medium)
                        }
                      }
                    }.padding(.horizontal, 12).frame(minWidth: 88, minHeight: 28)
                      .background(
                        hovered == i || index == i
                          ? Color.accentColor.opacity(0.09) : Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 12)
                      )
                      .overlay(
                        RoundedRectangle(cornerRadius: 12).strokeBorder(
                          index == i ? Color.accentColor : Color.primary.opacity(0.14),
                          lineWidth: index == i ? 2 : 1)
                      )
                      .contentShape(RoundedRectangle(cornerRadius: 12))
                  }.buttonStyle(.plain).onHover { inside in
                    if inside { hovered = i } else if hovered == i { hovered = nil }
                  }.accessibilityLabel(a.name + " " + k)
                  Menu {
                    Button(tr("integration.clear")) { manager.set("OFF", at: i) }
                    Button(tr("shortcuts.exclude_apps_or_paths")) { filtering = a }
                    if let action = ShortcutAction(rawValue: i) {
                      Button(tr("shortcuts.restore_default")) {
                        manager.set(ActionRegistry.baseline[action.rawValue], at: i)
                      }
                    } else if let recipe = manager.recipes.first(where: { $0.id.uuidString == a.id }
                    ) {
                      Button(tr("shortcuts.edit_action")) { editing = recipe }
                      Button(tr("shortcuts.delete_action"), role: .destructive) {
                        manager.deleteRecipe(recipe.id)
                      }
                    }
                  } label: {
                    Image(systemName: "ellipsis").frame(width: 26, height: 26)
                      .foregroundStyle(Color.primary.opacity(menuHover == i ? 0.9 : 0.48))
                      .background(
                        Color.primary.opacity(menuHover == i ? 0.06 : 0),
                        in: RoundedRectangle(cornerRadius: 7)
                      )
                      .contentShape(Rectangle())
                  }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .onHover { inside in
                      if inside { menuHover = i } else if menuHover == i { menuHover = nil }
                    }.help(
                      tr("shortcuts.shortcut_options_and_exclusions")
                    ).accessibilityLabel(a.name + tr("shortcuts.options"))
                }
                if let error = manager.errors[i] {
                  Text(error).font(.caption).foregroundStyle(.red).padding(.leading, 28)
                }
              }.settingsRow()
            }
          }.settingsCard()
        }.frame(height: 235)
        Text(
          tr("shortcuts.click_a_shortcut_to")
        ).settingsNote(indent: 42)
      }
      .onDisappear { stop() }
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) {
        _ in
        stop()
      }
      HStack {
        Menu(tr("shortcuts.presets")) {
          Button("F1 / F3") { manager.apply(["F1", "F3", "H", "C", "R"]) }
        }.fixedSize()
        Button(tr("shortcuts.add_action")) { editing = CaptureRecipe() }
          .sheet(item: $editing) { value in RecipeForm(recipe: value, save: manager.saveRecipe) }
          .sheet(item: $filtering) { row in
            ShortcutRuleForm(row: row, rules: (manager.rules[row.id] ?? []).joined(separator: "\n")) {
              manager.setRules($0, for: row.id)
            }
          }
        Spacer()
        Button(tr("shortcuts.advanced")) { more = true }.sheet(isPresented: $more) {
          InputOptions(environment: environment).defaultAppStorage(environment.preferences)
        }
        Button(tr("shortcuts.restore_defaults")) { manager.apply(ActionRegistry.baseline) }
      }
    }
  }
}

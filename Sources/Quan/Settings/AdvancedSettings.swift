import SwiftUI
import UniformTypeIdentifiers

struct KeyChord: Codable, Equatable {
  let key: String, mask: UInt
  var flags: NSEvent.ModifierFlags { .init(rawValue: mask) }
  var code: UInt16 {
    if key == "Esc" { return 53 }
    if key == "Space" { return 49 }
    guard let i = Shortcut.names.firstIndex(of: key) else { return .max }
    return UInt16(Shortcut.codes[i])
  }
  var label: String { Shortcut.mods.filter { flags.contains($0.0) }.map { $0.2 }.joined() + key }
  init(_ key: String, _ flags: NSEvent.ModifierFlags = []) {
    self.key = key
    mask = flags.intersection([.option, .command, .control, .shift]).rawValue
  }
  init?(_ event: NSEvent) {
    if event.keyCode == 49 {
      self.init("Space", event.modifierFlags)
      return
    }
    guard let i = Shortcut.codes.firstIndex(of: UInt32(event.keyCode)) else { return nil }
    self.init(Shortcut.names[i], event.modifierFlags)
  }
}

struct LocalBinding: Identifiable {
  let id: String
  let title: String
  let initial: KeyChord
  var context: String { String(id.prefix(while: { $0 != "." })) }
  func value(_ prefs: UserDefaults = AppEnvironment.current.preferences) -> KeyChord {
    guard let data = prefs.data(forKey: id),
      let chord = try? JSONDecoder().decode(KeyChord.self, from: data), chord.code != .max
    else { return initial }
    return chord
  }
  func set(_ chord: KeyChord, prefs: UserDefaults = AppEnvironment.current.preferences) -> Bool {
    let reserved: [KeyChord] =
      context == "editor"
      ? [.init("C"), .init("C", .shift), .init("C", .control), .init("F5")]
      : context == "history" ? [.init("F", .command)] : []
    guard !reserved.contains(chord),
      !Self.all.contains(where: { $0.id != id && $0.context == context && $0.value(prefs) == chord }
      )
    else { return false }
    prefs.set(try? JSONEncoder().encode(chord), forKey: id)
    return true
  }
  static var all: [Self] {
    CaptureTool.all.filter { $0.action != .cancel }.map(\.binding) + [
      Self(id: "pin.copy", title: tr("advanced.copy"), initial: KeyChord("C", .command)),
      Self(id: "pin.save", title: tr("advanced.save_as"), initial: KeyChord("S", .command)),
      Self(id: "pin.edit", title: tr("advanced.edit"), initial: KeyChord("Space")),
      Self(id: "pin.close", title: tr("advanced.close"), initial: KeyChord("W", .command)),
      Self(id: "history.copy", title: tr("advanced.copy"), initial: KeyChord("C", .command)),
      Self(id: "history.save", title: tr("advanced.save_as"), initial: KeyChord("S", .command)),
      Self(id: "history.preview", title: tr("advanced.preview"), initial: KeyChord("Space")),
      Self(id: "history.pin", title: tr("advanced.pin"), initial: KeyChord("P")),
    ]
  }
  static func match(_ context: String, _ event: NSEvent, prefs: UserDefaults = AppEnvironment.current.preferences)
    -> String?
  {
    guard let chord = KeyChord(event) else { return nil }
    return all.first { $0.context == context && $0.value(prefs) == chord }?.id
  }
}

struct LocalSettings: View {
  var prefs: UserDefaults = AppEnvironment.current.preferences
  @State private var recording: String?
  @State private var error: String?
  @State private var listener: Any?
  @State private var refresh = 0
  @State private var context = "editor"
  func stop() {
    if let listener { NSEvent.removeMonitor(listener) }
    listener = nil
    recording = nil
  }
  func record(_ binding: LocalBinding) {
    stop()
    error = nil
    recording = binding.id
    listener = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { e in
      if e.type != .keyDown {
        stop()
        return e
      }
      if e.keyCode == 53 {
        stop()
        return nil
      }
      guard let chord = KeyChord(e), binding.set(chord, prefs: prefs) else {
        error = tr("advanced.shortcut_unavailable_or_already")
        return nil
      }
      error = nil
      stop()
      refresh += 1
      return nil
    }
  }
  var body: some View {
    Picker("", selection: $context) {
      Text(tr("advanced.editor")).tag("editor")
      Text(tr("advanced.pin")).tag("pin")
      Text(tr("advanced.history")).tag("history")
    }.pickerStyle(.segmented).labelsHidden()
    if let error { Text(error).foregroundStyle(.red) }
    ScrollView {
      VStack(spacing: 0) {
        ForEach(LocalBinding.all.filter { $0.context == context }) { binding in
          SettingsControl(binding.title) {
            Button(
              recording == binding.id ? tr("advanced.press_a_key") : binding.value(prefs).label
            ) {
              record(binding)
            }
            .frame(minWidth: 78)
          }
          Divider()
        }
      }.id(refresh)
    }.frame(height: 290).onDisappear { stop() }
    Button(tr("advanced.restore_group_defaults")) {
      stop()
      LocalBinding.all.filter { $0.context == context }.forEach {
        prefs.removeObject(forKey: $0.id)
      }
      refresh += 1
      error = nil
    }
  }
}

struct InputOptions: View {
  let environment: AppEnvironment
  @AppStorage("lensZoom") var zoom = 7
  @AppStorage("lensGrid") var grid = false
  @AppStorage("lensHidden") var hidden = false
  @AppStorage("dwell") var dwell = 0.5
  @AppStorage("cornerModifier") var modifier = 0
  @State private var selected = [String]()
  @State private var excluded: [String]
  @State private var tab = 0
  @Environment(\.dismiss) var dismiss
  init(environment: AppEnvironment = .current) {
    self.environment = environment
    _excluded = State(initialValue: environment.preferences.stringArray(forKey: "excludedApps") ?? [])
  }
  var body: some View {
    VStack(spacing: 14) {
      Picker("", selection: $tab) {
        Text(tr("advanced.in_app_keys")).tag(0)
        Text(tr("advanced.lens")).tag(1)
        Text(tr("advanced.corners")).tag(2)
        Text(tr("advanced.exclude_apps")).tag(3)
        Text(tr("advanced.gesture")).tag(4)
      }.labelsHidden().pickerStyle(.segmented)
      if tab == 0 { LocalSettings(prefs: environment.preferences) }
      if tab == 4 { SuperCaptureOptions(environment: environment) }
      if tab == 1 {
        SettingsControl(tr("advanced.magnification")) {
          Picker("", selection: $zoom) {
            ForEach([3, 5, 7, 9, 11, 15], id: \.self) { Text("\($0)×").tag($0) }
          }.labelsHidden().fixedSize()
        }
        Toggle(tr("advanced.show_grid"), isOn: $grid)
        Toggle(
          tr("advanced.hide_lens_and_show"),
          isOn: $hidden)
      }
      if tab == 2 {
        ForEach(selected.indices, id: \.self) { i in
          SettingsControl(["↖", "↗", "↙", "↘"][i]) {
            Picker("", selection: $selected[i]) {
              Text(tr("advanced.off")).tag("")
              ForEach(ShortcutAction.allCases, id: \.rawValue) { a in Text(a.name).tag(a.id) }
            }.labelsHidden().frame(width: 260).onChange(of: selected[i]) {
              environment.preferences.set(selected[i], forKey: "corner\(i)")
              environment.agent.corners.install()
            }
          }
        }
        Picker(tr("advanced.modifier"), selection: $modifier) {
          ForEach(Array([tr("advanced.none"), "⌥", "⌘", "⌃", "⇧"].enumerated()), id: \.offset) {
            i, n in
            Text(n).tag(i)
          }
        }.pickerStyle(.segmented)
        Slider(value: $dwell, in: 0.1...2, step: 0.1) { Text(String(format: "%.1f s", dwell)) }
      }
      if tab == 3 {
        Text(
          tr("advanced.release_global_shortcuts_while")
        )
        .settingsNote()
        List(excluded, id: \.self) { id in
          HStack {
            Text(id)
            Spacer()
            Button {
              excluded.removeAll { $0 == id }
            } label: {
              Image(systemName: "minus.circle")
            }
          }
        }.frame(height: 234)
        Button(tr("advanced.add_application")) {
          let open = NSOpenPanel()
          open.directoryURL = URL(fileURLWithPath: "/Applications")
          open.allowedContentTypes = [.applicationBundle]
          if open.runModal() == .OK, let url = open.url,
            let id = Bundle(url: url)?.bundleIdentifier, !excluded.contains(id)
          {
            excluded.append(id)
          }
        }
      }
      Spacer()
      HStack {
        Spacer()
        Button(tr("advanced.done")) { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(20).frame(width: 474, height: 510)
      .onAppear { selected = (0..<4).map { CornerMonitor.value($0, prefs: environment.preferences)?.id ?? "" } }
      .onChange(of: excluded) {
        environment.preferences.set(excluded, forKey: "excludedApps")
        environment.agent.hotkeys.checkFrontmost()
      }
  }
}

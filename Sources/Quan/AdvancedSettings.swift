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
  func value(_ prefs: UserDefaults = defaults) -> KeyChord {
    guard let data = prefs.data(forKey: id),
      let chord = try? JSONDecoder().decode(KeyChord.self, from: data), chord.code != .max
    else { return initial }
    return chord
  }
  func set(_ chord: KeyChord, prefs: UserDefaults = defaults) -> Bool {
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
      Self(id: "pin.copy", title: tr("复制", "複製", "Copy"), initial: KeyChord("C", .command)),
      Self(id: "pin.save", title: tr("另存为", "另存新檔", "Save as"), initial: KeyChord("S", .command)),
      Self(id: "pin.edit", title: tr("编辑", "編輯", "Edit"), initial: KeyChord("Space")),
      Self(id: "pin.close", title: tr("关闭", "關閉", "Close"), initial: KeyChord("W", .command)),
      Self(id: "history.copy", title: tr("复制", "複製", "Copy"), initial: KeyChord("C", .command)),
      Self(id: "history.save", title: tr("另存为", "另存新檔", "Save as"), initial: KeyChord("S", .command)),
      Self(id: "history.preview", title: tr("预览", "預覽", "Preview"), initial: KeyChord("Space")),
      Self(id: "history.pin", title: tr("贴图", "貼圖", "Pin"), initial: KeyChord("P")),
    ]
  }
  static func match(_ context: String, _ event: NSEvent) -> String? {
    guard let chord = KeyChord(event) else { return nil }
    return all.first { $0.context == context && $0.value() == chord }?.id
  }
}

struct LocalSettings: View {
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
      guard let chord = KeyChord(e), binding.set(chord) else {
        error = tr("快捷键不可用或已被占用", "快速鍵無法使用或已被佔用", "Shortcut unavailable or already assigned")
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
      Text(tr("截图", "截圖", "Editor")).tag("editor")
      Text(tr("贴图", "貼圖", "Pin")).tag("pin")
      Text(tr("历史", "歷史", "History")).tag("history")
    }.pickerStyle(.segmented).labelsHidden()
    if let error { Text(error).foregroundStyle(.red) }
    ScrollView {
      VStack(spacing: 0) {
        ForEach(LocalBinding.all.filter { $0.context == context }) { binding in
          SettingsControl(binding.title) {
            Button(
              recording == binding.id ? tr("请按键…", "請按鍵…", "Press a key…") : binding.value().label
            ) {
              record(binding)
            }
            .frame(minWidth: 78)
          }
          Divider()
        }
      }.id(refresh)
    }.frame(height: 290).onDisappear { stop() }
    Button(tr("恢复本组默认快捷键", "恢復本組預設快速鍵", "Restore group defaults")) {
      stop()
      LocalBinding.all.filter { $0.context == context }.forEach {
        defaults.removeObject(forKey: $0.id)
      }
      refresh += 1
      error = nil
    }
  }
}

struct InputOptions: View {
  @AppStorage("lensZoom") var zoom = 7
  @AppStorage("lensGrid") var grid = false
  @AppStorage("lensHidden") var hidden = false
  @AppStorage("dwell") var dwell = 0.5
  @AppStorage("cornerModifier") var modifier = 0
  @State private var selected = [String]()
  @State private var excluded = defaults.stringArray(forKey: "excludedApps") ?? []
  @State private var tab = 0
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(spacing: 14) {
      Picker("", selection: $tab) {
        Text(tr("应用内快捷键", "App 內快速鍵", "In-app keys")).tag(0)
        Text(tr("放大镜", "放大鏡", "Lens")).tag(1)
        Text(tr("触发角", "熱點", "Corners")).tag(2)
        Text(tr("忽略应用", "忽略 App", "Exclude apps")).tag(3)
        Text(tr("手势", "手勢", "Gesture")).tag(4)
      }.labelsHidden().pickerStyle(.segmented)
      if tab == 0 { LocalSettings() }
      if tab == 4 { SuperCaptureOptions() }
      if tab == 1 {
        SettingsControl(tr("放大倍率", "放大倍率", "Magnification")) {
          Picker("", selection: $zoom) {
            ForEach([3, 5, 7, 9, 11, 15], id: \.self) { Text("\($0)×").tag($0) }
          }.labelsHidden().fixedSize()
        }
        Toggle(tr("显示网格", "顯示格線", "Show grid"), isOn: $grid)
        Toggle(
          tr("隐藏放大镜，仅显示颜色值", "隱藏放大鏡，僅顯示色碼", "Hide lens and show color values only"),
          isOn: $hidden)
      }
      if tab == 2 {
        ForEach(selected.indices, id: \.self) { i in
          SettingsControl(["↖", "↗", "↙", "↘"][i]) {
            Picker("", selection: $selected[i]) {
              Text(tr("停用", "停用", "Off")).tag("")
              ForEach(ShortcutAction.allCases, id: \.rawValue) { a in Text(a.name).tag(a.id) }
            }.labelsHidden().frame(width: 260).onChange(of: selected[i]) {
              defaults.set(selected[i], forKey: "corner\(i)")
              app.corners.install()
            }
          }
        }
        Picker(tr("修饰键", "變更鍵", "Modifier"), selection: $modifier) {
          ForEach(Array([tr("无", "無", "None"), "⌥", "⌘", "⌃", "⇧"].enumerated()), id: \.offset) {
            i, n in
            Text(n).tag(i)
          }
        }.pickerStyle(.segmented)
        Slider(value: $dwell, in: 0.1...2, step: 0.1) { Text(String(format: "%.1f s", dwell)) }
      }
      if tab == 3 {
        Text(
          tr(
            "前台应用在此列表中时暂停全局快捷键。", "前景 App 在此列表中時暫停全域快速鍵。",
            "Release global shortcuts while these apps are active.")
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
        Button(tr("添加应用…", "加入 App…", "Add application…")) {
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
        Button(tr("完成", "完成", "Done")) { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(20).frame(width: 474, height: 510)
      .onAppear { selected = (0..<4).map { CornerMonitor.value($0)?.id ?? "" } }
      .onChange(of: excluded) {
        defaults.set(excluded, forKey: "excludedApps")
        app.hotkeys.checkFrontmost()
      }
  }
}

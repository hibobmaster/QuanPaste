import AppKit

enum ShortcutAction: Int, CaseIterable, Sendable {
  case capture, pin, toggle, color, history, previous, active, delay, scroll, ocr, search
  var id: String { String(describing: self) }
  var name: String {
    switch self {
    case .capture: return tr("截图", "截圖", "Capture")
    case .pin: return tr("贴图", "貼圖", "Pin clipboard")
    case .toggle: return tr("隐藏 / 显示贴图", "隱藏 / 顯示貼圖", "Toggle pins")
    case .color: return tr("取色", "取色", "Pick color")
    case .history: return tr("历史记录", "歷史記錄", "History")
    case .previous: return tr("重复上次选区", "重複上次選取範圍", "Repeat last region")
    case .active: return tr("活动窗口", "使用中視窗", "Active window")
    case .delay: return tr("延时截图（3 秒）", "延時截圖（3 秒）", "Capture after 3 seconds")
    case .scroll: return tr("滚动长截图", "捲動長截圖", "Scrolling capture")
    case .ocr: return tr("框选识别文字", "框選辨識文字", "Recognize region")
    case .search: return tr("搜索历史", "搜尋歷史", "Search history")
    }
  }
  var icon: String {
    [
      "viewfinder", "pin", "eye", "eyedropper", "clock", "rectangle.dashed", "macwindow", "timer",
      "scroll", "text.viewfinder", "magnifyingglass",
    ][rawValue]
  }
}

enum ActionRegistry {
  static let baseline =
    defaultKeys + Array(repeating: "OFF", count: ShortcutAction.allCases.count - defaultKeys.count)
  static func checked(_ keys: [String]) -> [String]? {
    Rules.shortcutList(text: keys.joined(separator: ","), count: baseline.count)?
      .components(separatedBy: ",")
  }
  static func load(_ prefs: UserDefaults) -> [String] {
    let stored = prefs.dictionary(forKey: "globalActions") as? [String: String] ?? [:]
    let old =
      validKeys((prefs.stringArray(forKey: "keys") ?? []).joined(separator: ",")) ?? defaultKeys
    let fallback = old + baseline.dropFirst(old.count)
    let keys = ShortcutAction.allCases.map { stored[$0.id] ?? fallback[$0.rawValue] }
    return checked(keys) ?? fallback
  }
  static func save(_ keys: [String], _ prefs: UserDefaults) {
    prefs.set(
      Dictionary(uniqueKeysWithValues: zip(ShortcutAction.allCases.map(\.id), keys)),
      forKey: "globalActions")
    prefs.set(Array(keys.prefix(defaultKeys.count)), forKey: "keys")
  }
  @MainActor static func run(_ action: ShortcutAction) {
    guard !app.busy, app.panels.isEmpty else { return }
    switch action {
    case .capture, .pin, .toggle, .color, .history: app.action(action.rawValue)
    case .previous: app.begin(.previous)
    case .active:
      if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
        app.begin(.active(pid))
      }
    case .delay: app.captureSession.schedule(3, status: app.status) { app.begin() }
    case .scroll, .ocr:
      app.afterSelection = action
      app.begin()
    case .search: app.openSearch("")
    }
  }
}
extension Agent {
  @MainActor func openSearch(_ query: String) {
    pendingQuery = query
    windowsUI.open(true)
    DispatchQueue.main.async {
      NotificationCenter.default.post(name: .historyQuery, object: query)
    }
  }
}

@MainActor final class CornerMonitor {
  var local: Any?
  var global: Any?
  var pending: DispatchWorkItem?
  var current: Int?
  nonisolated static let modifiers: [NSEvent.ModifierFlags] = [[], .option, .command, .control, .shift]
  nonisolated static func corner(at p: CGPoint, in f: CGRect) -> Int? {
    guard f.insetBy(dx: -0.5, dy: -0.5).contains(p) else { return nil }
    let horizontal = p.x <= f.minX + 2 ? 0 : p.x >= f.maxX - 2 ? 1 : -1
    let vertical = p.y >= f.maxY - 2 ? 0 : p.y <= f.minY + 2 ? 2 : -1
    return horizontal >= 0 && vertical >= 0 ? horizontal + vertical : nil
  }
  nonisolated static func value(_ i: Int) -> ShortcutAction? {
    ShortcutAction.allCases.first { $0.id == defaults.string(forKey: "corner\(i)") }
  }
  func install() {
    if let local { NSEvent.removeMonitor(local) }
    if let global { NSEvent.removeMonitor(global) }
    local = nil
    global = nil
    pending?.cancel()
    current = nil
    guard (0..<4).contains(where: { Self.value($0) != nil }) else { return }
    global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .flagsChanged]) {
      [weak self] _ in Task { @MainActor in self?.track() }
    }
    local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .flagsChanged]) {
      [weak self] e in
      MainActor.assumeIsolated { self?.track() }
      return e
    }
  }
  func location() -> Int? {
    let i = defaults.integer(forKey: "cornerModifier")
    guard Self.modifiers.indices.contains(i),
      NSEvent.modifierFlags.intersection([.command, .control, .option, .shift]) == Self.modifiers[i]
    else { return nil }
    let p = NSEvent.mouseLocation
    return NSScreen.screens.compactMap { Self.corner(at: p, in: $0.frame) }.first
  }
  func track() {
    let corner = location()
    guard current != corner else { return }
    pending?.cancel()
    current = corner
    guard let corner, let action = Self.value(corner) else { return }
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard self?.location() == corner else { return }
        ActionRegistry.run(action)
      }
    }
    pending = work
    let dwell = defaults.object(forKey: "dwell") as? Double ?? 0.5
    DispatchQueue.main.asyncAfter(deadline: .now() + max(0.1, dwell), execute: work)
  }
}

struct LensOptions {
  let zoom: CGFloat
  let grid: Bool
  let hidden: Bool
  init(_ prefs: UserDefaults = defaults) {
    let v = prefs.integer(forKey: "lensZoom")
    zoom = CGFloat([3, 5, 7, 9, 11, 15].contains(v) ? v : 7)
    grid = prefs.bool(forKey: "lensGrid")
    hidden = prefs.bool(forKey: "lensHidden")
  }
  func sampleArea(_ sample: CGRect) -> CGRect {
    sample.insetBy(dx: -floor(87.5 / zoom), dy: -floor(52.5 / zoom))
  }
}

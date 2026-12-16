import AppKit

package enum ShortcutAction: Int, CaseIterable, Sendable {
  case capture, pin, toggle, color, history, previous, active, delay, scroll, ocr, search
  var id: String { String(describing: self) }
  var name: String {
    switch self {
    case .capture: return tr("actions.capture")
    case .pin: return tr("actions.pin_clipboard")
    case .toggle: return tr("actions.toggle_pins")
    case .color: return tr("actions.pick_color")
    case .history: return tr("actions.history")
    case .previous: return tr("actions.repeat_last_region")
    case .active: return tr("actions.active_window")
    case .delay: return tr("actions.capture_after_3_seconds")
    case .scroll: return tr("actions.scrolling_capture")
    case .ocr: return tr("actions.recognize_region")
    case .search: return tr("actions.search_history")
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
  @MainActor static func run(_ action: ShortcutAction, environment: AppEnvironment = .current) {
    let app = environment.agent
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
  private let environment: AppEnvironment
  init(environment: AppEnvironment = .current) { self.environment = environment }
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
  nonisolated static func value(_ i: Int, prefs: UserDefaults = AppEnvironment.current.preferences)
    -> ShortcutAction?
  {
    ShortcutAction.allCases.first { $0.id == prefs.string(forKey: "corner\(i)") }
  }
  func install() {
    if let local { NSEvent.removeMonitor(local) }
    if let global { NSEvent.removeMonitor(global) }
    local = nil
    global = nil
    pending?.cancel()
    current = nil
    let prefs = environment.preferences
    guard (0..<4).contains(where: { Self.value($0, prefs: prefs) != nil }) else { return }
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
    let i = environment.preferences.integer(forKey: "cornerModifier")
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
    let prefs = environment.preferences
    guard let corner, let action = Self.value(corner, prefs: prefs) else { return }
    let env = environment
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard self?.location() == corner else { return }
        ActionRegistry.run(action, environment: env)
      }
    }
    pending = work
    let dwell = prefs.object(forKey: "dwell") as? Double ?? 0.5
    DispatchQueue.main.asyncAfter(deadline: .now() + max(0.1, dwell), execute: work)
  }
}

struct LensOptions {
  let zoom: CGFloat
  let grid: Bool
  let hidden: Bool
  init(_ prefs: UserDefaults = AppEnvironment.current.preferences) {
    let v = prefs.integer(forKey: "lensZoom")
    zoom = CGFloat([3, 5, 7, 9, 11, 15].contains(v) ? v : 7)
    grid = prefs.bool(forKey: "lensGrid")
    hidden = prefs.bool(forKey: "lensHidden")
  }
  func sampleArea(_ sample: CGRect) -> CGRect {
    sample.insetBy(dx: -floor(87.5 / zoom), dy: -floor(52.5 / zoom))
  }
}

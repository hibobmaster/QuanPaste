package import AppKit

@MainActor func confirm(_ title: String, _ detail: String, _ action: String) -> Bool {
  let a = NSAlert()
  a.messageText = title
  a.informativeText = detail
  a.addButton(withTitle: action)
  a.addButton(withTitle: tr("recipe.cancel")).keyEquivalent = "\u{1b}"
  a.window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
  return a.runModal() == .alertFirstButtonReturn
}

@MainActor package final class PinManager: NSObject, NSMenuDelegate {
  let environment: AppEnvironment
  var archive: PinArchive?
  var redacting = Set<UUID>()
  package let disk = DispatchQueue(label: "QuanPaste.pins", qos: .utility)
  var pendingWrite: DispatchWorkItem?
  var panels = [Panel]()
  package var items: [Pin] { panels.compactMap { $0.contentView as? Pin } }
  package init(environment: AppEnvironment = .current) {
    self.environment = environment
    super.init()
  }
  // Persist ranks with opt-in pin archives only. Never copy group names to preferences.
  private(set) var groupOrder = [String]()
  var groups: [String] {
    let active = Set(items.map { $0.groupName })
    return groupOrder.filter(active.contains) + active.subtracting(groupOrder).sorted()
  }
  func restoreOrder(_ states: [PinState]) {
    let ranked = states.compactMap { state in state.rank.map { ($0, state.group) } }.sorted {
      $0 < $1
    }
    var seen = Set<String>()
    groupOrder = ranked.map(\.1).filter { seen.insert($0).inserted }
  }
  func pruneOrder() {
    guard !groupOrder.isEmpty else { return }
    let active = Set(items.map { $0.groupName })
    groupOrder.removeAll { !active.contains($0) }
  }
  func reorder(_ name: String, to index: Int) {
    var order = groups
    guard let old = order.firstIndex(of: name), order.indices.contains(index), old != index else {
      return
    }
    order.insert(order.remove(at: old), at: index)
    groupOrder = order
    changed()
  }
  func resetOrder() {
    groupOrder = []
    changed()
  }
  func rename(_ name: String, to value: String) {
    guard !value.isEmpty, name != value else { return }
    let pins = group(name)
    var order = groupOrder
    if let i = order.firstIndex(of: name), group(value).isEmpty { order[i] = value }
    pins.forEach { $0.groupName = value }
    groupOrder = order
    pruneOrder()
    changed()
  }
  var selected = Set<UUID>() { didSet { items.forEach { $0.needsDisplay = true } } }
  var solo: UUID?
  var beforeSolo = Set<UUID>()
  var dragStart: CGPoint?
  var dragFrames = [UUID: CGRect]()

  func group(_ name: String) -> [Pin] { items.filter { $0.groupName == name } }
  func targets(_ pin: Pin) -> [Pin] {
    selected.contains(pin.id) ? items.filter { selected.contains($0.id) } : [pin]
  }
  func remove(_ pin: Pin) {
    if solo == pin.id { exitSolo() }
    selected.remove(pin.id)
    beforeSolo.remove(pin.id)
    discard(pin.id)
    panels.removeAll { $0.contentView === pin }
    pruneOrder()
  }
  func toggle(_ pin: Pin) {
    if !selected.insert(pin.id).inserted { selected.remove(pin.id) }
  }
  func visible(_ pins: [Pin], _ show: Bool) {
    changed()
    for pin in pins {
      if show { pin.window?.orderFrontRegardless() } else { pin.window?.orderOut(nil) }
    }
  }
  func exitSolo() {
    guard solo != nil else { return }
    solo = nil
    for pin in items { visible([pin], beforeSolo.contains(pin.id)) }
    beforeSolo = []
  }
  func focus(_ pin: Pin) {
    if solo == pin.id {
      exitSolo()
      return
    }
    if solo == nil { beforeSolo = Set(items.filter { $0.window?.isVisible == true }.map(\.id)) }
    solo = pin.id
    visible(items.filter { $0.id != pin.id }, false)
    visible([pin], true)
  }
  func toggleVisibility(_ pins: [Pin]) {
    exitSolo()
    visible(pins, !pins.contains { $0.window?.isVisible == true })
  }
  func startDragging(_ pin: Pin, at point: CGPoint) {
    if !selected.contains(pin.id) { selected = [] }
    dragStart = point
    dragFrames = [:]
    for item in targets(pin) where !item.locked { dragFrames[item.id] = item.window?.frame }
  }
  func drag(to point: CGPoint) {
    guard let start = dragStart else { return }
    for item in items {
      guard let r = dragFrames[item.id] else { continue }
      item.window?.setFrameOrigin(
        CGPoint(x: r.minX + point.x - start.x, y: r.minY + point.y - start.y))
    }
  }
  func endDragging() {
    changed()
    dragStart = nil
    dragFrames = [:]
  }
  func alpha(_ pins: [Pin], delta: CGFloat) {
    changed()
    for pin in pins where !pin.locked {
      guard let w = pin.window else { continue }
      w.alphaValue = max(0.1, min(1, w.alphaValue + delta))
    }
  }
  @MainActor func close(_ pins: [Pin]) {
    guard
      pins.count <= 1
        || confirm(
          tr("pin.close_pins", pins.count),
          tr("pin.these_pins_will_be"),
          tr("advanced.close"))
    else { return }
    for pin in pins { pin.closePin() }
  }
  func label(_ group: String) -> String { group.isEmpty ? tr("pin.ungrouped") : group }
  @MainActor func addCommands(to menu: NSMenu, for pin: Pin) {
    menu.command(tr("pin.select") + "   ⌘ Click", checked: selected.contains(pin.id)) {
      [weak self, weak pin] in
      if let pin { self?.toggle(pin) }
    }
    menu.command(tr("pin.solo"), checked: solo == pin.id) { [weak self, weak pin] in
      if let pin { self?.focus(pin) }
    }
    let pins = targets(pin)
    let move = menu.group(tr("pin.move_to_group"))
    for name in (groups.contains("") ? groups : [""] + groups) {
      move.command(label(name), checked: name == pin.groupName) {
        pins.forEach { $0.groupName = name }
      }
    }
    move.command(tr("pin.new_group")) {
      guard
        let name = askText(tr("pin.group_name"))?.trimmingCharacters(
          in: .whitespacesAndNewlines), !name.isEmpty
      else { return }
      pins.forEach { $0.groupName = name }
    }
    if pins.count > 1 {
      let batch = menu.group(tr("pin.selected", pins.count))
      batch.command(tr("pin.decrease_opacity")) { [weak self] in
        self?.alpha(pins, delta: -0.1)
      }
      batch.command(tr("pin.increase_opacity")) { [weak self] in
        self?.alpha(pins, delta: 0.1)
      }
      batch.command(tr("pin.hide")) { [weak self] in
        self?.exitSolo()
        self?.visible(pins, false)
      }
      batch.command(tr("pin.deselect_all")) { [weak self] in self?.selected = [] }
      batch.command(tr("pin.close_selected")) { [weak self] in self?.close(pins) }
    }
  }
  package func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    if solo != nil {
      menu.command(tr("pin.exit_solo")) { [weak self] in self?.exitSolo() }
    }
    menu.command(tr("pin.show_all")) { [weak self] in
      guard let self else { return }
      exitSolo()
      visible(items, true)
    }
    menu.command(tr("pin.deselect_all")) { [weak self] in self?.selected = [] }
    menu.addItem(.separator())
    if !groupOrder.isEmpty {
      menu.command(tr("pin.sort_by_name")) { [weak self] in self?.resetOrder() }
    }
    let order = groups
    for (index, name) in order.enumerated() {
      let sub = menu.group(label(name) + "  (\(group(name).count))")
      sub.command(tr("pin.show_hide")) { [weak self] in
        if let self { toggleVisibility(group(name)) }
      }
      sub.command(tr("pin.select_group")) { [weak self] in
        if let self { selected = Set(group(name).map(\.id)) }
      }
      if index > 0 {
        sub.command(tr("pin.move_group_up")) { [weak self] in
          self?.reorder(name, to: index - 1)
        }
      }
      if index + 1 < order.count {
        sub.command(tr("pin.move_group_down")) { [weak self] in
          self?.reorder(name, to: index + 1)
        }
      }
      if index > 1 {
        sub.command(tr("pin.move_to_top")) { [weak self] in self?.reorder(name, to: 0) }
      }
      if !name.isEmpty {
        sub.command(tr("pin.rename")) { [weak self] in
          guard let self,
            let value = askText(tr("pin.group_name"), name)?.trimmingCharacters(
              in: .whitespacesAndNewlines), !value.isEmpty
          else { return }
          rename(name, to: value)
        }
        sub.command(tr("pin.ungroup")) { [weak self] in
          self?.group(name).forEach { $0.groupName = "" }
        }
      }
      sub.command(tr("pin.close_group")) { [weak self] in
        if let self { close(group(name)) }
      }
    }
  }
}

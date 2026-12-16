import AppKit

@MainActor func confirm(_ title: String, _ detail: String, _ action: String) -> Bool {
  let a = NSAlert()
  a.messageText = title
  a.informativeText = detail
  a.addButton(withTitle: action)
  a.addButton(withTitle: tr("取消", "取消", "Cancel")).keyEquivalent = "\u{1b}"
  a.window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
  return a.runModal() == .alertFirstButtonReturn
}

@MainActor final class PinManager: NSObject, NSMenuDelegate {
  var archive: PinArchive?
  var redacting = Set<UUID>()
  let disk = DispatchQueue(label: "QuanPaste.pins", qos: .utility)
  var pendingWrite: DispatchWorkItem?
  var panels = [Panel]()
  var items: [Pin] { panels.compactMap { $0.contentView as? Pin } }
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
          tr("关闭 \(pins.count) 张贴图？", "關閉 \(pins.count) 張貼圖？", "Close \(pins.count) pins?"),
          tr("将从桌面移除这些贴图。", "將從桌面移除這些貼圖。", "These pins will be removed from the desktop."),
          tr("关闭", "關閉", "Close"))
    else { return }
    for pin in pins { pin.closePin() }
  }
  func label(_ group: String) -> String { group.isEmpty ? tr("未分组", "未分組", "Ungrouped") : group }
  @MainActor func addCommands(to menu: NSMenu, for pin: Pin) {
    menu.command(tr("多选", "多選", "Select") + "   ⌘ Click", checked: selected.contains(pin.id)) {
      [weak self, weak pin] in
      if let pin { self?.toggle(pin) }
    }
    menu.command(tr("单独显示", "單獨顯示", "Solo"), checked: solo == pin.id) { [weak self, weak pin] in
      if let pin { self?.focus(pin) }
    }
    let pins = targets(pin)
    let move = menu.group(tr("移至分组", "移至分組", "Move to group"))
    for name in (groups.contains("") ? groups : [""] + groups) {
      move.command(label(name), checked: name == pin.groupName) {
        pins.forEach { $0.groupName = name }
      }
    }
    move.command(tr("新建分组…", "新增分組…", "New group…")) {
      guard
        let name = askText(tr("分组名称", "分組名稱", "Group name"))?.trimmingCharacters(
          in: .whitespacesAndNewlines), !name.isEmpty
      else { return }
      pins.forEach { $0.groupName = name }
    }
    if pins.count > 1 {
      let batch = menu.group(tr("已选 \(pins.count) 张", "已選 \(pins.count) 張", "\(pins.count) selected"))
      batch.command(tr("降低不透明度", "降低不透明度", "Decrease opacity")) { [weak self] in
        self?.alpha(pins, delta: -0.1)
      }
      batch.command(tr("增加不透明度", "提高不透明度", "Increase opacity")) { [weak self] in
        self?.alpha(pins, delta: 0.1)
      }
      batch.command(tr("隐藏", "隱藏", "Hide")) { [weak self] in
        self?.exitSolo()
        self?.visible(pins, false)
      }
      batch.command(tr("取消多选", "取消多選", "Deselect all")) { [weak self] in self?.selected = [] }
      batch.command(tr("全部关闭", "全部關閉", "Close selected")) { [weak self] in self?.close(pins) }
    }
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    if solo != nil {
      menu.command(tr("退出单独显示", "結束單獨顯示", "Exit Solo")) { [weak self] in self?.exitSolo() }
    }
    menu.command(tr("全部显示", "全部顯示", "Show all")) { [weak self] in
      guard let self else { return }
      exitSolo()
      visible(items, true)
    }
    menu.command(tr("取消多选", "取消多選", "Deselect all")) { [weak self] in self?.selected = [] }
    menu.addItem(.separator())
    if !groupOrder.isEmpty {
      menu.command(tr("恢复按名称排序", "恢復依名稱排序", "Sort by name")) { [weak self] in self?.resetOrder() }
    }
    let order = groups
    for (index, name) in order.enumerated() {
      let sub = menu.group(label(name) + "  (\(group(name).count))")
      sub.command(tr("显示 / 隐藏", "顯示 / 隱藏", "Show / hide")) { [weak self] in
        if let self { toggleVisibility(group(name)) }
      }
      sub.command(tr("选中整组", "選取整組", "Select group")) { [weak self] in
        if let self { selected = Set(group(name).map(\.id)) }
      }
      if index > 0 {
        sub.command(tr("分组上移", "分組上移", "Move group up")) { [weak self] in
          self?.reorder(name, to: index - 1)
        }
      }
      if index + 1 < order.count {
        sub.command(tr("分组下移", "分組下移", "Move group down")) { [weak self] in
          self?.reorder(name, to: index + 1)
        }
      }
      if index > 1 {
        sub.command(tr("移至首位", "移至首位", "Move to top")) { [weak self] in self?.reorder(name, to: 0) }
      }
      if !name.isEmpty {
        sub.command(tr("重命名…", "重新命名…", "Rename…")) { [weak self] in
          guard let self,
            let value = askText(tr("分组名称", "分組名稱", "Group name"), name)?.trimmingCharacters(
              in: .whitespacesAndNewlines), !value.isEmpty
          else { return }
          rename(name, to: value)
        }
        sub.command(tr("解散分组", "解散分組", "Ungroup")) { [weak self] in
          self?.group(name).forEach { $0.groupName = "" }
        }
      }
      sub.command(tr("关闭整组", "關閉整組", "Close group")) { [weak self] in
        if let self { close(group(name)) }
      }
    }
  }
}

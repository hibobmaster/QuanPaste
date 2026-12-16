import AppKit

extension Notification.Name {
  static let captureToolbarDidChange = Notification.Name("QuanPaste.captureToolbarDidChange")
}

enum ToolbarGroup: String, CaseIterable, Identifiable {
  case annotate, capture, edit, output

  var id: String { rawValue }
  var title: String {
    switch self {
    case .annotate: return tr("toolbar.annotations")
    case .capture: return tr("toolbar.smart_region")
    case .edit: return tr("toolbar.history")
    case .output: return tr("toolbar.output_close")
    }
  }
}

struct CaptureTool {
  enum Action: Equatable {
    case draw(AnnotationTool)
    case mask, recognize, scroll, quick, copyFile, external, region, undo, redo, pin, save, copy,
      cancel
  }
  let action: Action
  var tool: AnnotationTool? {
    if case .draw(let t) = action { return t }
    return nil
  }
  var id: String { tool?.rawValue ?? String(describing: action) }
  var group: ToolbarGroup {
    switch action {
    case .draw: return .annotate
    case .mask, .recognize, .scroll, .region: return .capture
    case .undo, .redo: return .edit
    case .quick, .copyFile, .external, .pin, .save, .copy, .cancel: return .output
    }
  }
  var isLocked: Bool { action == .copy || action == .cancel }
  let titleKey: String
  var title: String { tr(titleKey) }
  let icon: String
  let symbol: NSImage?
  var menuSymbol: NSImage? {
    NSImage(systemSymbolName: icon, accessibilityDescription: title)
  }
  let initial: KeyChord
  var binding: LocalBinding {
    LocalBinding(id: "editor." + id, title: title, initial: initial)
  }
  var key: String { binding.value().key }
  var flags: NSEvent.ModifierFlags { binding.value().flags }
  var shortcutLabel: String {
    let prefix = Shortcut.mods.filter { flags.contains($0.0) }.map { $0.2 }.joined()
    return prefix + key
  }
  init(
    _ action: Action, _ titleKey: String, _ icon: String, _ key: String,
    _ flags: NSEvent.ModifierFlags = []
  ) {
    self.action = action
    self.titleKey = titleKey
    self.icon = icon
    symbol = NSImage(
      systemSymbolName: icon, accessibilityDescription: L10n.tr(titleKey, language: .en))?
      .withSymbolConfiguration(.init(paletteColors: [.white]))
    initial = KeyChord(key, flags)
  }
  var hint: String {
    let suffix =
      action == .draw(.move)
      ? tr("toolbar.drag_to_lasso") : (action == .copy ? " / Enter" : "")
    return title + "  " + shortcutLabel + suffix
  }
  var code: UInt16 { binding.value().code }
  static let all = [
    CaptureTool(.draw(.move), "toolbar.tool.move", "arrow.up.and.down.and.arrow.left.and.right", "V"),
    CaptureTool(.draw(.rectangle), "style.rectangle", "rectangle", "R"),
    CaptureTool(.draw(.ellipse), "style.ellipse", "oval", "O"),
    CaptureTool(.draw(.arrow), "toolbar.tool.arrow", "arrow.up.right", "A"),
    CaptureTool(.draw(.line), "toolbar.tool.line", "line.diagonal", "L"),
    CaptureTool(.draw(.brush), "toolbar.tool.brush", "paintbrush", "B"),
    CaptureTool(.draw(.text), "toolbar.tool.text", "textformat", "T"),
    CaptureTool(.draw(.mosaic), "toolbar.tool.mosaic", "square.grid.3x3.fill", "M"),
    CaptureTool(.draw(.blur), "toolbar.tool.blur", "drop.halffull", "F"),
    CaptureTool(.draw(.redact), "toolbar.tool.redact", "rectangle.fill", "X"),
    CaptureTool(.draw(.highlighter), "toolbar.tool.highlighter", "highlighter", "H"),
    CaptureTool(.draw(.eraser), "toolbar.tool.erase_annotations", "eraser", "E"),
    CaptureTool(.draw(.number), "toolbar.tool.number", "1.circle", "N"),
    CaptureTool(
      .draw(.polyline), "toolbar.tool.polyline_double_click_to", "point.topleft.down.to.point.bottomright.curvepath",
      "D"),
    CaptureTool(.draw(.rounded), "toolbar.tool.rounded_rectangle", "rectangle.roundedtop", "U"),
    CaptureTool(.draw(.loupe), "toolbar.tool.magnify", "plus.magnifyingglass", "G"),
    CaptureTool(.mask, "toolbar.tool.mask_sensitive_data", "shield.lefthalf.filled", "Y"),
    CaptureTool(.recognize, "history.recognize_text_and_codes", "text.viewfinder", "K"),
    CaptureTool(.scroll, "actions.scrolling_capture", "scroll", "J"),
    CaptureTool(.region, "toolbar.tool.dimensions_and_aspect_ratio", "aspectratio", "I"),
    CaptureTool(.quick, "toolbar.tool.quick_save", "bolt", "S", [.shift, .command]),
    CaptureTool(.copyFile, "history.copy_image_and_file", "doc.on.clipboard", "C", [.option, .command]),
    CaptureTool(.external, "history.open_in_external_app", "arrow.up.right.square", "E", .command),
    CaptureTool(.undo, "toolbar.tool.undo", "arrow.uturn.backward", "Z", .command),
    CaptureTool(.redo, "toolbar.tool.redo", "arrow.uturn.forward", "Z", [.command, .shift]),
    CaptureTool(.pin, "advanced.pin", "pin", "P"),
    CaptureTool(.save, "recipe.save", "square.and.arrow.down", "S", .command),
    CaptureTool(.copy, "toolbar.tool.copy_screenshot", "doc.on.doc", "C", .command),
    CaptureTool(.cancel, "recipe.cancel", "xmark", "Esc"),
  ]
  static let indexByID: [String: Int] = Dictionary(
    uniqueKeysWithValues: all.enumerated().map { ($0.element.id, $0.offset) })
  static func index(_ code: UInt16, _ flags: NSEvent.ModifierFlags) -> Int? {
    all.firstIndex { $0.code == code && $0.flags == flags }
  }
}

struct ToolbarConfig: Codable, Equatable {
  static let preferenceKey = "captureToolbarConfig"
  static let lockedIDs: Set<String> = ["copy", "cancel"]
  static let defaultPinnedIDs: Set<String> = [
    "move", "rectangle", "arrow", "brush", "text", "number", "mosaic",
    "recognize", "scroll",
    "undo",
    "pin", "save", "copy", "cancel",
  ]
  static let defaultOrder: [String] = [
    "move", "rectangle", "arrow", "brush", "text", "number", "mosaic",
    "ellipse", "rounded", "line", "polyline", "highlighter", "blur", "redact", "loupe", "eraser",
    "recognize", "scroll", "mask", "region",
    "undo", "redo",
    "pin", "save", "quick", "copyFile", "external", "copy", "cancel",
  ]

  var pinned: Set<String>
  var order: [String]

  static let `default` = ToolbarConfig(pinned: defaultPinnedIDs, order: defaultOrder).normalized()
  static let allPinned = ToolbarConfig(
    pinned: Set(CaptureTool.all.map(\.id)), order: defaultOrder
  ).normalized()

  func normalized() -> ToolbarConfig {
    let validIDs = Set(CaptureTool.all.map(\.id))
    var seen = Set<String>()
    var deduped = [String]()
    for id in order where validIDs.contains(id) && seen.insert(id).inserted {
      deduped.append(id)
    }
    for id in Self.defaultOrder where validIDs.contains(id) && seen.insert(id).inserted {
      deduped.append(id)
    }
    for tool in CaptureTool.all where seen.insert(tool.id).inserted {
      deduped.append(tool.id)
    }
    var groupedOrder = [String]()
    for group in ToolbarGroup.allCases {
      var groupIDs = deduped.filter { id in
        guard let idx = CaptureTool.indexByID[id] else { return false }
        return CaptureTool.all[idx].group == group
      }
      if group == .output {
        groupIDs.removeAll { Self.lockedIDs.contains($0) }
        groupIDs.append(contentsOf: ["copy", "cancel"])
      }
      groupedOrder.append(contentsOf: groupIDs)
    }
    let normalizedPinned = pinned.intersection(validIDs).union(Self.lockedIDs)
    return ToolbarConfig(pinned: normalizedPinned, order: groupedOrder)
  }

  func isPinned(_ id: String) -> Bool {
    Self.lockedIDs.contains(id) || pinned.contains(id)
  }

  var hasFolded: Bool {
    pinned.count < CaptureTool.all.count
  }

  func orderedIDs(in group: ToolbarGroup) -> [String] {
    order.filter { id in
      guard let idx = CaptureTool.indexByID[id] else { return false }
      return CaptureTool.all[idx].group == group
    }
  }

  func orderedIndices(in group: ToolbarGroup) -> [Int] {
    orderedIDs(in: group).compactMap { CaptureTool.indexByID[$0] }
  }

  func pinnedIndices(in group: ToolbarGroup) -> [Int] {
    orderedIDs(in: group).filter { isPinned($0) }.compactMap { CaptureTool.indexByID[$0] }
  }

  func orderedTools(in group: ToolbarGroup) -> [CaptureTool] {
    orderedIndices(in: group).map { CaptureTool.all[$0] }
  }

  mutating func setPinned(_ id: String, _ enabled: Bool) {
    guard CaptureTool.indexByID[id] != nil, !Self.lockedIDs.contains(id) else { return }
    if enabled {
      pinned.insert(id)
    } else {
      pinned.remove(id)
    }
  }

  func canMove(_ id: String, in group: ToolbarGroup, by delta: Int) -> Bool {
    guard !Self.lockedIDs.contains(id), delta != 0 else { return false }
    let ids = orderedIDs(in: group).filter { !Self.lockedIDs.contains($0) }
    guard let idx = ids.firstIndex(of: id) else { return false }
    let target = idx + delta
    return ids.indices.contains(target)
  }

  mutating func move(_ id: String, in group: ToolbarGroup, by delta: Int) {
    guard canMove(id, in: group, by: delta) else { return }
    var mutableGroupIDs = orderedIDs(in: group).filter { !Self.lockedIDs.contains($0) }
    guard let idx = mutableGroupIDs.firstIndex(of: id) else { return }
    let target = idx + delta
    let item = mutableGroupIDs.remove(at: idx)
    mutableGroupIDs.insert(item, at: target)
    replaceGroupIDs(mutableGroupIDs, in: group)
  }

  mutating func move(_ id: String, before targetID: String, in group: ToolbarGroup) {
    guard id != targetID, !Self.lockedIDs.contains(id), !Self.lockedIDs.contains(targetID) else {
      return
    }
    var mutableGroupIDs = orderedIDs(in: group).filter { !Self.lockedIDs.contains($0) }
    guard let from = mutableGroupIDs.firstIndex(of: id),
      let to = mutableGroupIDs.firstIndex(of: targetID)
    else { return }
    let item = mutableGroupIDs.remove(at: from)
    mutableGroupIDs.insert(item, at: to)
    replaceGroupIDs(mutableGroupIDs, in: group)
  }

  private mutating func replaceGroupIDs(_ mutableGroupIDs: [String], in group: ToolbarGroup) {
    var result = [String]()
    var inserted = false
    for existing in order {
      let existingGroup = CaptureTool.indexByID[existing].map { CaptureTool.all[$0].group }
      if existingGroup == group {
        if !inserted {
          result.append(contentsOf: mutableGroupIDs)
          if group == .output { result.append(contentsOf: ["copy", "cancel"]) }
          inserted = true
        }
      } else {
        result.append(existing)
      }
    }
    order = result
    self = normalized()
  }

  static func load(from prefs: UserDefaults = AppEnvironment.current.preferences) -> ToolbarConfig {
    guard let data = prefs.data(forKey: preferenceKey),
      let decoded = try? JSONDecoder().decode(ToolbarConfig.self, from: data)
    else {
      return .default
    }
    return decoded.normalized()
  }

  func save(to prefs: UserDefaults = AppEnvironment.current.preferences) {
    let clean = normalized()
    prefs.set(try? JSONEncoder().encode(clean), forKey: Self.preferenceKey)
    NotificationCenter.default.post(name: .captureToolbarDidChange, object: nil)
  }
}

struct ToolbarLayout: Equatable {
  static let itemWidth: CGFloat = 34
  static let minItemWidth: CGFloat = 28
  static let barHeight: CGFloat = 38
  static let horizontalPadding: CGFloat = 4
  static let dividerSlotWidth: CGFloat = 9

  struct Slot: Equatable {
    let index: Int
    let localX: CGFloat
    let width: CGFloat
  }

  let totalWidth: CGFloat
  let slots: [Slot]
  let dividerXs: [CGFloat]
  var indices: [Int] { slots.map(\.index) }
  var visibleSet: Set<Int> { Set(indices.filter { $0 >= 0 }) }

  static func build(config: ToolbarConfig, maxWidth: CGFloat) -> ToolbarLayout {
    let clean = config.normalized()
    let clampedMax = max(0, maxWidth)
    var leftSections: [[Int]] = [
      clean.pinnedIndices(in: .annotate),
      clean.pinnedIndices(in: .capture),
      clean.pinnedIndices(in: .edit),
    ]
    var outputSection = clean.pinnedIndices(in: .output)

    func requiredWidth(itemWidth: CGFloat, includeMore: Bool) -> CGFloat {
      var sectionCount = leftSections.filter { !$0.isEmpty }.count
      if includeMore { sectionCount += 1 }
      if !outputSection.isEmpty { sectionCount += 1 }
      let dividers = max(0, sectionCount - 1)
      let buttons = leftSections.reduce(0) { $0 + $1.count } + (includeMore ? 1 : 0) + outputSection.count
      return horizontalPadding * 2 + CGFloat(buttons) * itemWidth + CGFloat(dividers) * dividerSlotWidth
    }

    var needsMore = clean.hasFolded || requiredWidth(itemWidth: minItemWidth, includeMore: false) > clampedMax
    while requiredWidth(itemWidth: minItemWidth, includeMore: needsMore) > clampedMax {
      needsMore = true
      if let sectionIdx = leftSections.lastIndex(where: { !$0.isEmpty }) {
        leftSections[sectionIdx].removeLast()
      } else if outputSection.count > 1 {
        if let nonLockedIdx = outputSection.firstIndex(where: { !CaptureTool.all[$0].isLocked }) {
          outputSection.remove(at: nonLockedIdx)
        } else {
          outputSection.removeFirst()
        }
      } else {
        break
      }
    }

    let orderedSections = (leftSections + (needsMore ? [[-1]] : []) + [outputSection]).filter {
      !$0.isEmpty
    }
    let buttonCount = orderedSections.reduce(0) { $0 + $1.count }
    let dividerCount = max(0, orderedSections.count - 1)
    let fixedOverhead = horizontalPadding * 2 + CGFloat(dividerCount) * dividerSlotWidth
    let naturalWidth = fixedOverhead + CGFloat(buttonCount) * itemWidth
    let totalWidth = min(clampedMax, naturalWidth)
    let slotWidth = buttonCount > 0 ? max(1, (totalWidth - fixedOverhead) / CGFloat(buttonCount)) : 0

    var slots = [Slot]()
    var dividerXs = [CGFloat]()
    var x = horizontalPadding
    for (sectionPos, section) in orderedSections.enumerated() {
      if sectionPos > 0 {
        dividerXs.append(x + dividerSlotWidth / 2)
        x += dividerSlotWidth
      }
      for index in section {
        slots.append(Slot(index: index, localX: x, width: slotWidth))
        x += slotWidth
      }
    }
    return ToolbarLayout(totalWidth: totalWidth, slots: slots, dividerXs: dividerXs)
  }
}

extension Editor {
  var barVisible: Bool { !picker && selection != nil && initial == nil }
  var toolbarLayout: ToolbarLayout {
    ToolbarLayout.build(config: toolbarConfig, maxWidth: bounds.width)
  }
  var toolbarIndices: [Int] { toolbarLayout.indices }
  var cellWidth: CGFloat {
    toolbarLayout.slots.first?.width ?? ToolbarLayout.itemWidth
  }
  var activeFoldedTool: CaptureTool? {
    guard let idx = CaptureTool.all.firstIndex(where: { $0.tool == tool }),
      !toolbarLayout.visibleSet.contains(idx)
    else { return nil }
    return CaptureTool.all[idx]
  }
  func slotRect(for toolIndex: Int) -> CGRect? {
    guard let slot = toolbarLayout.slots.first(where: { $0.index == toolIndex }) else { return nil }
    return CGRect(x: bar.minX + slot.localX, y: bar.minY, width: slot.width, height: bar.height)
  }
  func button(at p: CGPoint) -> Int? {
    guard barVisible, bar.contains(p) else { return nil }
    let localX = p.x - bar.minX
    return toolbarLayout.slots.first(where: {
      localX >= $0.localX && localX <= $0.localX + $0.width
    })?.index
  }
  @objc func reloadToolbarConfig() {
    toolbarConfig = ToolbarConfig.load(from: toolbarPrefs)
    highlighted = nil
    showHint = false
    needsDisplay = true
  }
  func moreMenu() -> NSMenu {
    let menu = NSMenu()
    let layout = toolbarLayout
    let hiddenSet = Set(CaptureTool.all.indices).subtracting(layout.visibleSet)
    let cleanConfig = toolbarConfig.normalized()
    var hasTools = false
    for group in ToolbarGroup.allCases {
      let groupHidden = cleanConfig.orderedIndices(in: group).filter { hiddenSet.contains($0) }
      guard !groupHidden.isEmpty else { continue }
      if hasTools { menu.addItem(.separator()) }
      menu.addItem(NSMenuItem.sectionHeader(title: group.title))
      hasTools = true
      for index in groupHidden {
        let entry = CaptureTool.all[index]
        let item = MenuCommand(entry.hint, checked: entry.tool == tool) { [weak self] in
          self?.performTool(index)
        }
        item.image = entry.menuSymbol
        menu.addItem(item)
      }
    }
    if hasTools { menu.addItem(.separator()) }
    let customize = MenuCommand(
      tr("toolbar.customize_toolbar")
    ) { [weak self] in
      self?.openToolbarCustomizer()
    }
    customize.image = NSImage(
      systemSymbolName: "slider.horizontal.3",
      accessibilityDescription: tr("toolbar.customize_toolbar_2"))
    menu.addItem(customize)
    return menu
  }
  func toolbarContextMenu() -> NSMenu {
    let menu = NSMenu()
    let customize = MenuCommand(
      tr("toolbar.customize_toolbar")
    ) { [weak self] in
      self?.openToolbarCustomizer()
    }
    customize.image = NSImage(
      systemSymbolName: "slider.horizontal.3",
      accessibilityDescription: tr("toolbar.customize_toolbar_2"))
    menu.addItem(customize)
    let reset = MenuCommand(
      tr("toolbar.reset_toolbar_to_defaults")
    ) { [weak self] in
      guard let self else { return }
      ToolbarConfig.default.save(to: self.toolbarPrefs)
      self.reloadToolbarConfig()
    }
    reset.image = NSImage(
      systemSymbolName: "arrow.counterclockwise",
      accessibilityDescription: tr("toolbar.reset_toolbar_to_defaults"))
    menu.addItem(reset)
    return menu
  }
  func openToolbarCustomizer() {
    ToolbarCustomizerPanel.shared.show(
      prefs: toolbarPrefs, hostWindow: window, environment: environment
    ) { [weak self] in
      self?.reloadToolbarConfig()
    }
  }
  func performTool(_ i: Int) {
    if i == -1 {
      commitInlineText()
      let anchor = slotRect(for: -1)
      let point = CGPoint(x: anchor?.minX ?? bar.midX, y: anchor?.minY ?? bar.minY)
      moreMenu().popUp(positioning: nil, at: point, in: self)
      return
    }
    if CaptureTool.all[i].action == .cancel {
      cancelInlineText()
    } else if inlineText != nil {
      commitInlineText()
    }
    if draft?.tool == .polyline { finishPolyline() }
    switch CaptureTool.all[i].action {
    case .quick: finish(.quick)
    case .external: finish(.external)
    case .copyFile: finish(.copyFile)
    case .mask: maskSensitive()
    case .recognize:
      if let image = crop() {
        RecognitionPanel.shared.show(image, pasteboard: environment.pasteboard)
      }
    case .scroll: startScroll()
    case .region: regionMenu()
    case .undo: back(false)
    case .redo: back(true)
    case .pin: finish(.pin)
    case .save: finish(.save)
    case .copy: finish(.copy)
    case .cancel: environment.agent.end()
    case .draw(let value):
      clearSizeHint()
      session.selected = []
      session.lastCommittedID = nil
      tool = value
    }
    needsDisplay = true
  }
  func hoverButton(_ i: Int?) {
    guard i != highlighted else { return }
    highlighted = i
    showHint = false
    hintTask?.cancel()
    if let i {
      let task = DispatchWorkItem { [weak self] in
        guard let self, self.highlighted == i else { return }
        self.showHint = true
        self.needsDisplay = true
      }
      hintTask = task
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: task)
    }
    needsDisplay = true
  }
  func drawToolbar() {
    let layout = toolbarLayout
    NSColor(white: 0.12, alpha: 0.96).setFill()
    NSBezierPath(roundedRect: bar, xRadius: 9, yRadius: 9).fill()
    NSColor.white.withAlphaComponent(0.18).setFill()
    for localX in layout.dividerXs {
      let divider = CGRect(
        x: bar.minX + localX - 0.5, y: bar.minY + 9, width: 1, height: max(0, bar.height - 18))
      divider.fill()
    }
    let foldedActive = activeFoldedTool
    for slot in layout.slots {
      let cell = CGRect(
        x: bar.minX + slot.localX, y: bar.minY, width: slot.width, height: bar.height)
      if slot.index == -1 {
        if foldedActive != nil || highlighted == -1 {
          (foldedActive != nil ? NSColor.systemBlue : NSColor.white.withAlphaComponent(0.2)).setFill()
          NSBezierPath(roundedRect: cell.insetBy(dx: 2, dy: 4), xRadius: 6, yRadius: 6).fill()
        }
        if let active = foldedActive, let symbol = active.symbol {
          let f = min(19 / symbol.size.height, max(1, cell.width - 8) / symbol.size.width)
          let size = CGSize(width: symbol.size.width * f, height: symbol.size.height * f)
          symbol.draw(
            in: CGRect(
              x: cell.midX - size.width / 2 - 1, y: cell.midY - size.height / 2 + 1,
              width: size.width, height: size.height))
          if let badge = NSImage(
            systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [.white.withAlphaComponent(0.92)]))
          {
            let badgeRect = CGRect(x: cell.maxX - 10.5, y: cell.minY + 5, width: 7, height: 5)
            badge.draw(in: badgeRect)
          }
        } else if let moreSymbol = NSImage(
          systemSymbolName: "ellipsis", accessibilityDescription: nil)?
          .withSymbolConfiguration(.init(paletteColors: [.white]))
        {
          let f = min(16 / moreSymbol.size.height, max(1, cell.width - 8) / moreSymbol.size.width)
          let size = CGSize(width: moreSymbol.size.width * f, height: moreSymbol.size.height * f)
          moreSymbol.draw(
            in: CGRect(
              x: cell.midX - size.width / 2, y: cell.midY - size.height / 2, width: size.width,
              height: size.height))
        } else {
          "•••".draw(
            at: CGPoint(x: cell.midX - 10, y: cell.midY - 8),
            withAttributes: [.foregroundColor: NSColor.white])
        }
        continue
      }
      let action = CaptureTool.all[slot.index]
      if action.tool == tool || highlighted == slot.index {
        (action.tool == tool ? NSColor.systemBlue : NSColor.white.withAlphaComponent(0.2)).setFill()
        NSBezierPath(roundedRect: cell.insetBy(dx: 2, dy: 4), xRadius: 6, yRadius: 6).fill()
      }
      if let symbol = action.symbol {
        let f = min(21 / symbol.size.height, max(1, cell.width - 4) / symbol.size.width)
        let size = CGSize(width: symbol.size.width * f, height: symbol.size.height * f)
        symbol.draw(
          in: CGRect(
            x: cell.midX - size.width / 2, y: cell.midY - size.height / 2, width: size.width,
            height: size.height))
      }
    }
    guard let i = highlighted, let slot = layout.slots.first(where: { $0.index == i }), showHint
    else {
      return
    }
    let hint: String
    if i == -1 {
      if let foldedActive {
        hint = tr("toolbar.more_active") + foldedActive.hint
      } else {
        hint = tr("toolbar.more_tools_and_actions")
      }
    } else {
      hint = CaptureTool.all[i].hint
    }
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.white,
    ]
    let width = ceil(hint.size(withAttributes: attrs).width) + 20
    let x = bar.minX + slot.localX + slot.width / 2 - width / 2
    let rect = CGRect(
      x: max(0, min(bounds.width - width, x)), y: bar.minY >= 35 ? bar.minY - 34 : bar.maxY + 6,
      width: width, height: 28)
    NSColor(white: 0.1, alpha: 0.98).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
    hint.draw(at: CGPoint(x: rect.minX + 10, y: rect.minY + 6), withAttributes: attrs)
  }
}

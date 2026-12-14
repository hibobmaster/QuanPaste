import AppKit

struct AnnotationStyle: Codable, Equatable {
  var rgb = 0xFF3B30
  var opacity: CGFloat = 1
  var width: CGFloat = 3
  var filled = false
  var strength: CGFloat = 12
  var color: NSColor { NSColor(rgb: rgb) }
}

extension NSColor {
  convenience init(rgb: Int) {
    self.init(
      srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: 1)
  }
}

struct StylePalette {
  let prefs: UserDefaults
  init(_ prefs: UserDefaults = defaults) { self.prefs = prefs }
  static let colors = [0xFF3B30, 0xFF9500, 0xFFCC00, 0x34C759, 0x007AFF, 0xAF52DE, 0, 0xFFFFFF]
  var favorites: [Int] {
    guard let list = prefs.array(forKey: "palette") as? [Int], list.count == 8 else {
      return Self.colors
    }
    return list
  }
  var recent: [Int] { prefs.array(forKey: "recentColors") as? [Int] ?? [] }
  func remember(_ rgb: Int) {
    prefs.set([rgb] + recent.filter { $0 != rgb }.prefix(7), forKey: "recentColors")
  }
  func move(_ source: Int, _ target: Int) {
    var list = favorites
    guard list.indices.contains(source), list.indices.contains(target) else { return }
    let rgb = list.remove(at: source)
    list.insert(rgb, at: target)
    prefs.set(list, forKey: "palette")
  }
  func add(_ rgb: Int) {
    prefs.set([rgb] + favorites.filter { $0 != rgb }.prefix(7), forKey: "palette")
  }
  func load(_ tool: AnnotationTool) -> AnnotationStyle {
    if let data = prefs.data(forKey: "style." + tool.rawValue),
      let style = try? JSONDecoder().decode(AnnotationStyle.self, from: data)
    {
      return style
    }
    return AnnotationStyle()
  }
  func save(_ style: AnnotationStyle, for tool: AnnotationTool) {
    prefs.set(try? JSONEncoder().encode(style), forKey: "style." + tool.rawValue)
  }
}

@MainActor func askText(_ title: String, _ value: String = "", hint: String = "") -> String? {
  let dialog = NSAlert()
  let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 310, height: 26))
  field.stringValue = value
  dialog.messageText = title
  dialog.informativeText = hint
  dialog.accessoryView = field
  dialog.window.initialFirstResponder = field
  dialog.addButton(withTitle: tr("确定", "OK"))
  dialog.addButton(withTitle: tr("取消", "Cancel")).keyEquivalent = "\u{1b}"
  dialog.window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
  NSApp.activate(ignoringOtherApps: true)
  return dialog.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
}

final class MenuCommand: NSMenuItem {
  private var callback: () -> Void = {}
  init(_ title: String, checked: Bool = false, _ callback: @escaping () -> Void) {
    super.init(title: title, action: #selector(run), keyEquivalent: "")
    self.callback = callback
    target = self
    state = checked ? .on : .off
  }
  required init(coder: NSCoder) { fatalError() }
  @objc private func run() { callback() }
}

struct StyleCell {
  let title: String
  var rgb: Int?
  var width: CGFloat {
    rgb != nil
      ? 24
      : max(
        34,
        ceil((title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12)]).width)
          + 20)
  }
  var run: (NSMenu) -> Void
}

extension Editor {
  var styleTool: AnnotationTool { tool }
  var style: AnnotationStyle { palette.load(styleTool) }
  func updateStyle(_ edit: (inout AnnotationStyle) -> Void) {
    var value = style
    edit(&value)
    palette.save(value, for: styleTool)
    needsDisplay = true
  }
  func setRGB(_ rgb: Int) {
    palette.remember(rgb)
    updateStyle { $0.rgb = rgb }
  }
  func styleCells() -> [StyleCell] {
    let tool = styleTool
    guard barVisible, tool != .move, tool != .redact else { return [] }
    let current = style
    var items = [StyleCell]()
    func option(
      _ title: String, _ key: WritableKeyPath<AnnotationStyle, CGFloat>, _ choices: [Int],
      _ factor: CGFloat = 1
    ) {
      let v = Int((current[keyPath: key] * factor).rounded())
      items.append(
        StyleCell(title: "\(title) \(v) ▾") { [weak self] menu in
          for n in choices {
            menu.addItem(
              MenuCommand("\(n)", checked: n == v) {
                self?.updateStyle { $0[keyPath: key] = CGFloat(n) / factor }
              })
          }
        })
    }
    if tool.filtered {
      option(tr("强度", "Strength"), \.strength, [2, 4, 6, 8, 12, 16, 24, 32, 48, 64])
      return items
    }
    for rgb in palette.favorites {
      items.append(
        StyleCell(title: String(format: "#%06X", rgb), rgb: rgb) { [weak self] _ in
          self?.setRGB(rgb)
        })
    }
    items.append(
      StyleCell(title: "+") { [weak self] menu in
        guard let self else { return }
        menu.addItem(
          MenuCommand(tr("自定义颜色…", "Custom color…")) { [weak self] in
            guard
              let value = askText(
                tr("输入颜色", "Enter color"), String(format: "#%06X", current.rgb), hint: "#RRGGBB")
            else { return }
            let hex = value.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
            guard hex.count == 6, hex.allSatisfy(\.isHexDigit), let rgb = Int(hex, radix: 16) else {
              NSSound.beep()
              return
            }
            self?.setRGB(rgb)
          })
        menu.addItem(
          MenuCommand(tr("将当前颜色加入常用", "Add to favorites")) { [weak self] in
            self?.palette.add(current.rgb)
            self?.needsDisplay = true
          })
        menu.addItem(
          MenuCommand(tr("重置常用颜色", "Reset favorites")) { [weak self] in
            self?.palette.prefs.removeObject(forKey: "palette")
            self?.needsDisplay = true
          })
        if !palette.recent.isEmpty { menu.addItem(.separator()) }
        for color in palette.recent {
          let item = MenuCommand(String(format: "#%06X", color), checked: color == current.rgb) {
            [weak self] in self?.setRGB(color)
          }
          item.image = NSImage(size: CGSize(width: 15, height: 15), flipped: false) { rect in
            NSColor(rgb: color).setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
          }
          menu.addItem(item)
        }
      })
    if tool != .text {
      option(tr("粗细", "Width"), \.width, [1, 2, 3, 4, 5, 6, 8, 10, 12, 16, 24, 32])
    }
    option(tr("不透明度", "Opacity %"), \.opacity, Array(stride(from: 10, through: 100, by: 10)), 100)
    if tool == .rectangle || tool == .ellipse {
      items.append(
        StyleCell(title: current.filled ? tr("实心", "Solid") : tr("空心", "Outline")) {
          [weak self] _ in self?.updateStyle { $0.filled.toggle() }
        })
    }
    return items
  }
  func styleLayout() -> [(StyleCell, CGRect)] {
    var cells = styleCells()
    guard !cells.isEmpty else { return [] }
    var width = cells.reduce(CGFloat(10)) { $0 + $1.width }
    if width > bounds.width {
      var overflow = [StyleCell]()
      while width + 40 > bounds.width, let last = cells.popLast() {
        overflow.insert(last, at: 0)
        width -= last.width
      }
      let more = StyleCell(title: "…") { menu in
        for option in overflow {
          let entry = MenuCommand(option.title) { option.run(NSMenu()) }
          // Build menus lazily for both toggles and value pickers.
          if option.title.contains("▾") || option.title == "+" {
            let sub = NSMenu()
            option.run(sub)
            entry.submenu = sub
          }
          menu.addItem(entry)
        }
      }
      cells.append(more)
      width += more.width
    }
    let above = bar.midY > (selection ?? hover).midY / scale
    let y =
      (above && bar.maxY + 40 <= bounds.height) || bar.minY < 40 ? bar.maxY + 4 : bar.minY - 40
    var x = max(0, min(bounds.width - width, bar.maxX - width)) + 5
    return cells.map { cell in
      defer { x += cell.width }
      return (cell, CGRect(x: x, y: y, width: cell.width, height: 36))
    }
  }
  func drawStyles() {
    let cells = styleLayout()
    guard let first = cells.first, let last = cells.last else { return }
    NSColor(white: 0.12, alpha: 0.97).setFill()
    NSBezierPath(roundedRect: first.1.union(last.1).insetBy(dx: -5, dy: 0), xRadius: 9, yRadius: 9)
      .fill()
    let active = style.rgb
    for (cell, rect) in cells {
      if let rgb = cell.rgb {
        NSColor(rgb: rgb).setFill()
        NSBezierPath(ovalIn: rect.insetBy(dx: 4, dy: 10)).fill()
        if rgb == active {
          NSColor.white.setStroke()
          let path = NSBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 8))
          path.lineWidth = 1.5
          path.stroke()
        }
      } else {
        let attrs: [NSAttributedString.Key: Any] = [
          .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white,
        ]
        let size = cell.title.size(withAttributes: attrs)
        cell.title.draw(
          at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
          withAttributes: attrs)
      }
    }
  }
  func pressStyle(at point: CGPoint) -> Bool {
    let cells = styleLayout()
    guard let i = cells.firstIndex(where: { $0.1.contains(point) }) else { return false }
    let cell = cells[i]
    if cell.0.rgb != nil {
      draggingColor = i
      return true
    }
    let menu = NSMenu()
    cell.0.run(menu)
    if !menu.items.isEmpty {
      menu.popUp(positioning: nil, at: CGPoint(x: cell.1.minX, y: cell.1.minY), in: self)
    }
    return true
  }
  func finishColorDrag(at point: CGPoint) {
    guard let i = draggingColor else { return }
    draggingColor = nil
    let cells = styleLayout()
    guard let j = cells.firstIndex(where: { $0.1.contains(point) }), cells[j].0.rgb != nil else {
      return
    }
    if i == j { cells[j].0.run(NSMenu()) } else { palette.move(i, j) }
    needsDisplay = true
  }
}

import AppKit

struct AnnotationStyle: Codable, Equatable {
  var rgb = 0xFF3B30
  var opacity: CGFloat = 1
  var width: CGFloat = 3
  var filled = false
  var strength: CGFloat = 12
  enum Stroke: String, Codable, CaseIterable { case solid, dashed, dotted }
  enum Arrow: String, Codable, CaseIterable { case forward, reverse, both }
  var dash = Stroke.solid
  var arrow = Arrow.forward
  var head: ArrowHead?
  var region: MarkRegion?
  var radius: CGFloat = 10
  var magnification: CGFloat = 2
  var fontSize: CGFloat = 20
  var fontName = ""
  var background = false
  var backgroundRGB = 0xffffff
  var outline: CGFloat = 0
  var outlineRGB = 0
  var square = false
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
  var shareCode: String { favorites.map { String(format: "#%06X", $0) }.joined(separator: " ") }
  func importCode(_ text: String) -> Bool {
    guard text.utf8.count <= 256 else { return false }
    let parts = text.split(whereSeparator: { $0.isWhitespace || $0 == "," })
    guard parts.count == 8 else { return false }
    let values = parts.compactMap { part -> Int? in
      let hex = part.first == "#" ? part.dropFirst() : part
      guard hex.count == 6, hex.allSatisfy(\.isHexDigit) else { return nil }
      return Int(hex, radix: 16)
    }
    guard Set(values).count == 8 else { return false }
    prefs.set(values, forKey: "palette")
    return true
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
    if tool == .highlighter { return AnnotationStyle(rgb: 0xFFDD00, opacity: 0.4, width: 16) }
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
  dialog.addButton(withTitle: tr("确定", "確定", "OK"))
  dialog.addButton(withTitle: tr("取消", "取消", "Cancel")).keyEquivalent = "\u{1b}"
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
  var tip: Int?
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
  var styleTool: AnnotationTool { selectedMarks.last?.tool ?? tool }
  var style: AnnotationStyle { selectedMarks.last?.style ?? palette.load(styleTool) }
  func updateStyle(_ edit: (inout AnnotationStyle) -> Void) {
    var value = style
    let oldWidth = value.width
    edit(&value)
    if value.width != oldWidth {
      var tips = palette.tips(styleTool)
      tips.widths[tips.active] = value.width
      palette.saveTips(tips, for: styleTool)
    }
    session.applyStyle(value, for: styleTool)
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
    if !tool.regions.isEmpty {
      let region = current.region(for: tool)
      items.append(
        StyleCell(title: region.title(for: tool) + " ▾") { [weak self] menu in
          for shape in tool.regions {
            menu.addItem(
              MenuCommand(shape.title(for: tool), checked: shape == region) {
                self?.updateStyle { $0.region = shape }
              })
          }
        })
      if tool == .eraser { return items }
    }
    if tool == .loupe {
      option(tr("倍率", "倍率", "Zoom"), \.magnification, [2, 3, 4, 6, 8])
      return items
    }
    if tool.filtered {
      option(tr("强度", "強度", "Strength"), \.strength, [2, 4, 6, 8, 12, 16, 24, 32, 48, 64])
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
          MenuCommand(tr("自定义颜色…", "自訂顏色…", "Custom color…")) { [weak self] in
            guard
              let value = askText(
                tr("输入颜色", "輸入顏色", "Enter color"), String(format: "#%06X", current.rgb),
                hint: "#RRGGBB")
            else { return }
            let hex = value.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
            guard hex.count == 6, hex.allSatisfy(\.isHexDigit), let rgb = Int(hex, radix: 16) else {
              NSSound.beep()
              return
            }
            self?.setRGB(rgb)
          })
        menu.addItem(
          MenuCommand(tr("将当前颜色加入常用", "將目前顏色加入常用", "Add to favorites")) { [weak self] in
            self?.palette.add(current.rgb)
            self?.needsDisplay = true
          })
        menu.addItem(
          MenuCommand(tr("重置常用颜色", "重設常用顏色", "Reset favorites")) { [weak self] in
            self?.palette.prefs.removeObject(forKey: "palette")
            self?.needsDisplay = true
          })
        menu.addItem(
          MenuCommand(tr("复制调色板", "複製調色盤", "Copy palette")) { [weak self] in
            guard let code = self?.palette.shareCode else { return }
            actionPasteboard.clearContents()
            actionPasteboard.setString(code, forType: .string)
          })
        menu.addItem(
          MenuCommand(tr("导入调色板…", "匯入調色盤…", "Import palette…")) { [weak self] in
            guard let self,
              let code = askText(
                tr("替换常用颜色", "取代常用顏色", "Replace favorites"),
                hint: tr(
                  "粘贴 8 个不同的 #RRGGBB 色值，用空格分隔。",
                  "貼上 8 個不同的 #RRGGBB 色碼，以空格分隔。",
                  "Paste eight unique #RRGGBB values separated by spaces."))
            else { return }
            guard self.palette.importCode(code) else {
              alert(
                tr(
                  "需要 8 个不同的 #RRGGBB 色值。", "需要 8 個不同的 #RRGGBB 色碼。",
                  "Expected eight unique #RRGGBB values."))
              return
            }
            self.needsDisplay = true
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
    if tool == .text || tool == .number {
      option(
        tr("字号", "字級", "Size"), \.fontSize, [10, 12, 14, 16, 18, 20, 24, 28, 32, 40, 48, 64, 80, 96])
    } else if current.region(for: tool) == .standard {
      items += tipCells()
      option(tr("粗细", "粗細", "Width"), \.width, [1, 2, 3, 4, 5, 6, 8, 10, 12, 16, 24, 32])
    }
    option(
      tr("不透明度", "不透明度", "Opacity %"), \.opacity, Array(stride(from: 10, through: 100, by: 10)),
      100)
    if tool.shape {
      items.append(
        StyleCell(title: current.filled ? tr("实心", "實心", "Solid") : tr("空心", "空心", "Outline")) {
          [weak self] _ in self?.updateStyle { $0.filled.toggle() }
        })
    }
    if tool == .rounded { option(tr("圆角", "圓角", "Radius"), \.radius, [2, 4, 8, 10, 16, 24, 32, 64]) }
    if tool == .text {
      items.append(
        StyleCell(title: tr("文字样式 ▾", "文字樣式 ▾", "Text style ▾")) { [weak self] menu in
          for name in ["", "Helvetica", "Menlo", "Georgia", "PingFangSC-Regular", "STSong"] {
            menu.addItem(
              MenuCommand(
                name.isEmpty ? tr("系统粗体", "系統粗體", "System bold") : name,
                checked: current.fontName == name
              ) {
                self?.updateStyle { $0.fontName = name }
              })
          }
          menu.addItem(.separator())
          menu.addItem(
            MenuCommand(tr("背景填充", "背景填滿", "Fill background"), checked: current.background) {
              self?.updateStyle { $0.background.toggle() }
            })
          for (title, key) in [
            (tr("背景色", "背景色", "Background"), \AnnotationStyle.backgroundRGB),
            (tr("描边色", "外框色", "Outline"), \AnnotationStyle.outlineRGB),
          ] {
            menu.addItem(
              MenuCommand(title + "…") {
                guard
                  let input = askText(
                    title, String(format: "#%06X", current[keyPath: key]), hint: "#RRGGBB")
                else { return }
                let hex = input.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
                guard hex.count == 6, hex.allSatisfy(\.isHexDigit), let rgb = Int(hex, radix: 16)
                else {
                  NSSound.beep()
                  return
                }
                self?.updateStyle { $0[keyPath: key] = rgb }
              })
          }
        })
      option(tr("描边", "外框", "Stroke"), \.outline, [0, 1, 2, 3, 4, 6, 8])
    } else if tool == .number {
      items.append(
        StyleCell(title: tr("起始序号", "起始序號", "Start") + " \(nextNumber)") { [weak self] _ in
          guard let self,
            let input = askText(tr("起始序号", "起始序號", "First number"), String(nextNumber)),
            let n = Int(input), (0...9999).contains(n)
          else { return }
          nextNumber = n
          needsDisplay = true
        })
      items.append(
        StyleCell(title: current.square ? "■" : "●") { [weak self] _ in
          self?.updateStyle { $0.square.toggle() }
        })
    } else if !(tool.shape && current.filled) && current.region(for: tool) == .standard {
      let lines = ["━━", "┅┅", "···"]
      items.append(
        StyleCell(
          title: lines[AnnotationStyle.Stroke.allCases.firstIndex(of: current.dash)!] + " ▾"
        ) { [weak self] menu in
          for (label, stroke) in zip(lines, AnnotationStyle.Stroke.allCases) {
            menu.addItem(
              MenuCommand(label, checked: current.dash == stroke) {
                self?.updateStyle { $0.dash = stroke }
              })
          }
        })
      if tool == .arrow {
        let head = current.head ?? .open
        items.append(
          StyleCell(title: head.label + " ▾") { [weak self] menu in
            for shape in ArrowHead.allCases {
              menu.addItem(
                MenuCommand(shape.label, checked: head == shape) {
                  self?.updateStyle { $0.head = shape }
                })
            }
          })
        items.append(
          StyleCell(title: "↔ ▾") { [weak self] menu in
            for (label, dir) in zip(["→", "←", "↔"], AnnotationStyle.Arrow.allCases) {
              menu.addItem(
                MenuCommand(label, checked: current.arrow == dir) {
                  self?.updateStyle { $0.arrow = dir }
                })
            }
          })
      }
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
    if i == j {
      cells[j].0.run(NSMenu())
    } else {
      let swatches = cells.indices.filter { cells[$0].0.rgb != nil }
      if let from = swatches.firstIndex(of: i), let to = swatches.firstIndex(of: j) {
        palette.move(from, to)
      }
    }
    needsDisplay = true
  }
}

struct PenTips: Codable, Equatable {
  var widths: [CGFloat]
  var active = 0
  mutating func resize(_ count: Int) {
    let count = min(5, max(1, count))
    widths = Array(widths.prefix(count))
    for w in [1, 3, 6, 12, 24, 32] where widths.count < count && !widths.contains(CGFloat(w)) {
      widths.append(CGFloat(w))
    }
    active = min(active, count - 1)
  }
}
extension StylePalette {
  func tips(_ tool: AnnotationTool) -> PenTips {
    if let data = prefs.data(forKey: "tips." + tool.rawValue),
      let tips = try? JSONDecoder().decode(PenTips.self, from: data),
      (1...5).contains(tips.widths.count), tips.widths.indices.contains(tips.active),
      tips.widths.allSatisfy({ (1...64).contains($0) })
    {
      return tips
    }
    return PenTips(widths: [load(tool).width])
  }
  func saveTips(_ tips: PenTips, for tool: AnnotationTool) {
    prefs.set(try? JSONEncoder().encode(tips), forKey: "tips." + tool.rawValue)
  }
}
extension Editor {
  func chooseTip(_ index: Int, delta: CGFloat = 0) {
    var tips = palette.tips(styleTool)
    guard tips.widths.indices.contains(index) else { return }
    tips.active = index
    tips.widths[index] = min(64, max(1, tips.widths[index] + delta))
    palette.saveTips(tips, for: styleTool)
    updateStyle { $0.width = tips.widths[index] }
  }
  func tipCells() -> [StyleCell] {
    let tips = palette.tips(styleTool)
    var cells = tips.widths.enumerated().map { i, w in
      StyleCell(title: (i == tips.active ? "● " : "○ ") + String(Int(w)), tip: i) { [weak self] _ in
        self?.chooseTip(i)
      }
    }
    cells.append(
      StyleCell(title: tr("笔尖 ▾", "筆尖 ▾", "Tips ▾")) { [weak self] menu in
        for n in 1...5 {
          menu.addItem(
            MenuCommand(String(n), checked: n == tips.widths.count) {
              guard let self else { return }
              var next = tips
              next.resize(n)
              self.palette.saveTips(next, for: self.styleTool)
              self.chooseTip(next.active)
            })
        }
      })
    return cells
  }
}

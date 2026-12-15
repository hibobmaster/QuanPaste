import AppKit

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
  let hans: String
  let hant: String
  let en: String
  var title: String { tr(hans, hant, en) }
  let icon: String
  let symbol: NSImage?
  let initial: KeyChord
  var binding: LocalBinding {
    let id = tool?.rawValue ?? String(describing: action)
    return LocalBinding(id: "editor." + id, title: title, initial: initial)
  }
  var key: String { binding.value().key }
  var flags: NSEvent.ModifierFlags { binding.value().flags }
  init(
    _ action: Action, _ hans: String, _ hant: String, _ en: String, _ icon: String, _ key: String,
    _ flags: NSEvent.ModifierFlags = []
  ) {
    self.action = action
    self.hans = hans
    self.hant = hant
    self.en = en
    self.icon = icon
    symbol = NSImage(systemSymbolName: icon, accessibilityDescription: en)?
      .withSymbolConfiguration(.init(paletteColors: [.white]))
    initial = KeyChord(key, flags)
  }
  var hint: String {
    let prefix = Shortcut.mods.filter { flags.contains($0.0) }.map { $0.2 }.joined()
    let suffix =
      action == .draw(.move)
      ? tr(" · ⌥ 拖动套索", " · ⌥ 拖曳套索", " · ⌥ drag to lasso") : (action == .copy ? " / Enter" : "")
    return title + "  " + prefix + key + suffix
  }
  var code: UInt16 { binding.value().code }
  static let all = [
    CaptureTool(.draw(.move), "移动", "移動", "Move", "arrow.up.and.down.and.arrow.left.and.right", "V"),
    CaptureTool(.draw(.rectangle), "矩形", "矩形", "Rectangle", "rectangle", "R"),
    CaptureTool(.draw(.ellipse), "椭圆", "橢圓", "Ellipse", "oval", "O"),
    CaptureTool(.draw(.arrow), "箭头", "箭頭", "Arrow", "arrow.up.right", "A"),
    CaptureTool(.draw(.line), "直线", "直線", "Line", "line.diagonal", "L"),
    CaptureTool(.draw(.brush), "画笔", "畫筆", "Brush", "paintbrush", "B"),
    CaptureTool(.draw(.text), "文字", "文字", "Text", "textformat", "T"),
    CaptureTool(.draw(.mosaic), "马赛克", "馬賽克", "Mosaic", "square.grid.3x3.fill", "M"),
    CaptureTool(.draw(.blur), "模糊", "模糊", "Blur", "drop.halffull", "F"),
    CaptureTool(.draw(.redact), "黑色遮挡", "黑色遮蔽", "Redact", "rectangle.fill", "X"),
    CaptureTool(.draw(.highlighter), "荧光笔", "螢光筆", "Highlighter", "highlighter", "H"),
    CaptureTool(.draw(.eraser), "擦除标注", "清除標註", "Erase annotations", "eraser", "E"),
    CaptureTool(.draw(.number), "序号", "序號", "Number", "1.circle", "N"),
    CaptureTool(
      .draw(.polyline), "折线 · 双击结束", "折線 · 連按兩下結束", "Polyline · Double-click to finish",
      "point.topleft.down.to.point.bottomright.curvepath", "D"),
    CaptureTool(.draw(.rounded), "圆角矩形", "圓角矩形", "Rounded rectangle", "rectangle.roundedtop", "U"),
    CaptureTool(.draw(.loupe), "放大标注", "放大標註", "Magnify", "plus.magnifyingglass", "G"),
    CaptureTool(.mask, "自动遮挡敏感信息", "自動遮蔽敏感資訊", "Mask sensitive data", "shield.lefthalf.filled", "Y"),
    CaptureTool(.recognize, "识别文字与条码", "辨識文字與條碼", "Recognize text and codes", "text.viewfinder", "K"),
    CaptureTool(.scroll, "滚动长截图", "捲動長截圖", "Scrolling capture", "scroll", "J"),
    CaptureTool(.region, "选区尺寸与比例", "選取範圍尺寸與比例", "Dimensions and aspect ratio", "aspectratio", "I"),
    CaptureTool(.quick, "快速保存", "快速儲存", "Quick save", "bolt", "S", [.shift, .command]),
    CaptureTool(
      .copyFile, "复制图片和文件", "複製圖片與檔案", "Copy image and file", "doc.on.clipboard", "C",
      [.option, .command]),
    CaptureTool(
      .external, "用外部应用打开", "以外部 App 開啟", "Open in external app", "arrow.up.right.square", "E",
      .command),
    CaptureTool(.undo, "撤销", "復原", "Undo", "arrow.uturn.backward", "Z", .command),
    CaptureTool(.redo, "重做", "重做", "Redo", "arrow.uturn.forward", "Z", [.command, .shift]),
    CaptureTool(.pin, "贴图", "貼圖", "Pin", "pin", "P"),
    CaptureTool(.save, "保存", "儲存", "Save", "square.and.arrow.down", "S", .command),
    CaptureTool(.copy, "复制截图", "複製截圖", "Copy screenshot", "doc.on.doc", "C", .command),
    CaptureTool(.cancel, "取消", "取消", "Cancel", "xmark", "Esc"),
  ]
  static func index(_ code: UInt16, _ flags: NSEvent.ModifierFlags) -> Int? {
    all.firstIndex { $0.code == code && $0.flags == flags }
  }
}

extension Editor {
  var barVisible: Bool { !picker && selection != nil && initial == nil }
  var toolbarIndices: [Int] {
    let count = CaptureTool.all.count
    let capacity = max(1, Int(bounds.width / 28))
    if capacity >= count { return Array(0..<count) }
    let tail = min(4, capacity - 1)
    return Array(0..<(capacity - tail - 1)) + [-1] + Array((count - tail)..<count)
  }
  var cellWidth: CGFloat { bar.width / CGFloat(toolbarIndices.count) }
  func button(at p: CGPoint) -> Int? {
    guard barVisible, bar.contains(p) else { return nil }
    let buttons = toolbarIndices
    return buttons[min(buttons.count - 1, Int((p.x - bar.minX) / cellWidth))]
  }
  func performTool(_ i: Int) {
    if i == -1 {
      let menu = NSMenu()
      for (index, entry) in CaptureTool.all.enumerated() where !toolbarIndices.contains(index) {
        menu.addItem(
          MenuCommand(entry.hint, checked: entry.tool == tool) { [weak self] in
            self?.performTool(index)
          })
      }
      menu.popUp(positioning: nil, at: CGPoint(x: bar.midX, y: bar.minY), in: self)
      return
    }
    if draft?.tool == .polyline { finishPolyline() }
    switch CaptureTool.all[i].action {
    case .quick: finish(.quick)
    case .external: finish(.external)
    case .copyFile: finish(.copyFile)
    case .mask: maskSensitive()
    case .recognize: if let image = crop() { RecognitionPanel.shared.show(image) }
    case .scroll: startScroll()
    case .region: regionMenu()
    case .undo: back(false)
    case .redo: back(true)
    case .pin: finish(.pin)
    case .save: finish(.save)
    case .copy: finish(.copy)
    case .cancel: app.end()
    case .draw(let value):
      session.selected = []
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
    NSColor(white: 0.12, alpha: 0.96).setFill()
    NSBezierPath(roundedRect: bar, xRadius: 9, yRadius: 9).fill()
    for (slot, i) in toolbarIndices.enumerated() {
      let cell = CGRect(
        x: bar.minX + CGFloat(slot) * cellWidth, y: bar.minY, width: cellWidth, height: bar.height)
      if i == -1 {
        "•••".draw(
          at: CGPoint(x: cell.midX - 10, y: cell.midY - 8),
          withAttributes: [.foregroundColor: NSColor.white])
        continue
      }
      let action = CaptureTool.all[i]
      if action.tool == tool || highlighted == i {
        (action.tool == tool ? NSColor.systemBlue : NSColor.white.withAlphaComponent(0.2)).setFill()
        NSBezierPath(roundedRect: cell.insetBy(dx: 2, dy: 4), xRadius: 6, yRadius: 6).fill()
      }
      if let symbol = action.symbol {
        let f = min(21 / symbol.size.height, (cellWidth - 4) / symbol.size.width)
        let size = CGSize(width: symbol.size.width * f, height: symbol.size.height * f)
        symbol.draw(
          in: CGRect(
            x: cell.midX - size.width / 2, y: cell.midY - size.height / 2, width: size.width,
            height: size.height))
      }
    }
    guard let i = highlighted, i >= 0, let slot = toolbarIndices.firstIndex(of: i), showHint else {
      return
    }
    let hint = CaptureTool.all[i].hint
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.white,
    ]
    let width = ceil(hint.size(withAttributes: attrs).width) + 20
    let x = bar.minX + (CGFloat(slot) + 0.5) * cellWidth - width / 2
    let rect = CGRect(
      x: max(0, min(bounds.width - width, x)), y: bar.minY >= 35 ? bar.minY - 34 : bar.maxY + 6,
      width: width, height: 28)
    NSColor(white: 0.1, alpha: 0.98).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
    hint.draw(at: CGPoint(x: rect.minX + 10, y: rect.minY + 6), withAttributes: attrs)
  }
}

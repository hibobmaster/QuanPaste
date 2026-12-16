import AppKit
import SwiftUI

struct StyleCell {
  let title: String
  var rgb: Int?
  var tip: Int?
  var scrollTarget: StyleSizeTarget? = nil
  var isActive = false
  var maxWidth: CGFloat? = nil
  var fontWeight: NSFont.Weight = .medium
  var italicLabel = false
  var popoverKind: StylePopoverKind? = nil
  var width: CGFloat {
    if rgb != nil { return 40 }
    let font = labelFont
    let compact = title == "B" || title == "I"
    let minW: CGFloat = compact ? 28 : 34
    let padW: CGFloat = compact ? 14 : 20
    let natural = max(
      minW, ceil((title as NSString).size(withAttributes: [.font: font]).width) + padW)
    if let maxWidth { return min(maxWidth, natural) }
    return natural
  }
  var labelFont: NSFont {
    if italicLabel {
      return SystemFontCatalog.shared.font(
        for: AnnotationStyle(fontSize: 12, bold: fontWeight == .bold, italic: true), size: 12)
    }
    return NSFont.systemFont(ofSize: 12, weight: fontWeight)
  }
  var run: (NSMenu) -> Void
}


extension Editor {
  var styleTool: AnnotationTool {
    if inlineText != nil { return .text }
    return selectedMarks.last?.tool ?? tool
  }
  var activeEditableMark: Annotation? {
    if inlineText != nil { return nil }
    if let selected = selectedMarks.last { return selected }
    guard let id = session.lastCommittedID else { return nil }
    return marks.last { $0.id == id && $0.tool == tool }
  }
  var style: AnnotationStyle {
    if let inline = inlineText { return inline.style }
    return activeEditableMark?.style ?? palette.load(styleTool)
  }
  func updateStyle(_ edit: (inout AnnotationStyle) -> Void) {
    var value = style
    let oldWidth = value.width
    edit(&value)
    if styleTool.freehand && value.width != oldWidth {
      var tips = palette.tips(styleTool)
      tips.widths[tips.active] = value.width
      palette.saveTips(tips, for: styleTool)
    }
    if inlineText != nil {
      inlineText?.style = value
      palette.save(value, for: .text)
      syncInlineTextOverlay()
      needsDisplay = true
      return
    }
    session.applyStyle(
      value, for: styleTool, targetID: session.selected.isEmpty ? activeEditableMark?.id : nil)
    palette.save(value, for: styleTool)
    needsDisplay = true
  }
  func setRGB(_ rgb: Int) {
    palette.remember(rgb)
    updateStyle { $0.rgb = rgb }
  }
  func closeColorPicker() {
    colorPopover?.performClose(nil)
    colorPopover = nil
    activePopoverKind = nil
  }
  func toggleColorPicker(at rect: CGRect) {
    toggleStylePopover(.color, at: rect)
  }
  func openColorPicker(at rect: CGRect) {
    openStylePopover(.color, at: rect)
  }
  func toggleStylePopover(_ kind: StylePopoverKind, at rect: CGRect) {
    if let popover = colorPopover, popover.isShown, activePopoverKind == kind {
      closeColorPicker()
      return
    }
    openStylePopover(kind, at: rect)
  }
  func openStylePopover(_ kind: StylePopoverKind, at rect: CGRect) {
    closeColorPicker()
    window?.makeKey()
    let popover = NSPopover()
    popover.behavior = .transient
    popover.animates = true
    let delegate = StylePopoverDelegate()
    delegate.onClose = { [weak self] in
      guard let self else { return }
      self.colorPopover = nil
      self.activePopoverKind = nil
      if let tv = self.inlineText?.overlay.textView {
        self.window?.makeFirstResponder(tv)
      }
    }
    popoverDelegate = delegate
    popover.delegate = delegate

    let rootView: AnyView
    switch kind {
    case .color:
      rootView = AnyView(
        StyleColorPickerView(
          initialRGB: style.rgb,
          recent: palette.recent,
          onPreview: { [weak self] rgb in
            self?.updateStyle { $0.rgb = rgb }
          },
          onCommit: { [weak self] rgb in
            self?.setRGB(rgb)
          },
          onOpenSystemPanel: { [weak self] rgb in
            self?.closeColorPicker()
            StyleColorPanelController.shared.show(initialRGB: rgb) { [weak self] picked in
              self?.setRGB(picked)
            }
          }
        ))
    case .font:
      rootView = AnyView(
        StyleFontPickerView(
          selectedFontName: style.fontName,
          recentFonts: palette.recentFonts,
          onSelect: { [weak self] family in
            guard let self else { return }
            if !family.isEmpty { self.palette.rememberFont(family) }
            self.updateStyle { $0.fontName = family }
          }
        ))
    case .effects:
      rootView = AnyView(
        StyleTextEffectsView(
          initialStyle: style,
          recentColors: palette.recent,
          onUpdate: { [weak self] edit in
            self?.updateStyle(edit)
          },
          onRememberColor: { [weak self] rgb in
            self?.palette.remember(rgb)
          },
          onOpenSystemPanel: { [weak self] rgb, apply in
            self?.closeColorPicker()
            StyleColorPanelController.shared.show(initialRGB: rgb) { picked in
              apply(picked)
            }
          }
        ))
    }

    let controller = NSHostingController(rootView: rootView)
    controller.view.layoutSubtreeIfNeeded()
    popover.contentSize = controller.view.fittingSize
    popover.contentViewController = controller
    let edge: NSRectEdge = rect.minY < bar.minY ? .minY : .maxY
    colorPopover = popover
    activePopoverKind = kind
    popover.show(relativeTo: rect, of: self, preferredEdge: edge)
  }
  func styleCells() -> [StyleCell] {
    let tool = styleTool
    guard barVisible, tool != .move, tool != .redact else { return [] }
    let current = style
    var items = [StyleCell]()
    func scrollTarget(for key: WritableKeyPath<AnnotationStyle, CGFloat>) -> StyleSizeTarget? {
      switch key {
      case \.fontSize: return .fontSize
      case \.strength: return .strength
      case \.magnification: return .magnification
      case \.radius: return .radius
      case \.opacity: return .opacity
      default: return nil
      }
    }
    func option(
      _ title: String, _ key: WritableKeyPath<AnnotationStyle, CGFloat>, _ choices: [Int],
      _ factor: CGFloat = 1
    ) {
      let v = Int((current[keyPath: key] * factor).rounded())
      items.append(
        StyleCell(title: "\(title) \(v) ▾", scrollTarget: scrollTarget(for: key)) { [weak self] menu in
          for n in choices {
            menu.addItem(
              MenuCommand("\(n)", checked: n == v) {
                self?.updateStyle { $0[keyPath: key] = CGFloat(n) / factor }
              })
          }
        })
    }
    func addRegionCell() {
      guard !tool.regions.isEmpty else { return }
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
    }
    if tool == .eraser {
      addRegionCell()
      return items
    }
    if tool == .loupe {
      option(tr("style.zoom"), \.magnification, [2, 3, 4, 6, 8])
      return items
    }
    if tool.filtered {
      addRegionCell()
      option(tr("style.strength"), \.strength, [2, 4, 6, 8, 12, 16, 24, 32, 48, 64])
      return items
    }
    items.append(
      StyleCell(
        title: String(format: "#%06X", current.rgb), rgb: current.rgb, scrollTarget: .opacity,
        popoverKind: .color
      ) {
        [weak self] _ in
        guard let self, let rect = self.styleLayout().first(where: { $0.0.rgb != nil })?.1 else {
          return
        }
        self.toggleStylePopover(.color, at: rect)
      })
    if tool == .text {
      items.append(
        StyleCell(
          title: SystemFontCatalog.shared.displayName(for: current.fontName) + " ▾",
          maxWidth: 128,
          popoverKind: .font
        ) { [weak self] _ in
          guard let self,
            let rect = self.styleLayout().first(where: { $0.0.popoverKind == .font })?.1
          else { return }
          self.toggleStylePopover(.font, at: rect)
        })
      option(
        tr("style.size"), \.fontSize, [10, 12, 14, 16, 18, 20, 24, 28, 32, 40, 48, 64, 80, 96])
      let traits =
        inlineText?.overlay.activeTraits() ?? (bold: current.bold, italic: current.italic)
      items.append(
        StyleCell(title: "B", isActive: traits.bold, fontWeight: .bold) { [weak self] _ in
          self?.toggleTextTrait(.bold)
        })
      items.append(
        StyleCell(title: "I", isActive: traits.italic, italicLabel: true) { [weak self] _ in
          self?.toggleTextTrait(.italic)
        })
      option(
        tr("style.opacity_2"), \.opacity, Array(stride(from: 10, through: 100, by: 10)),
        100)
      let hasEffects = current.background || current.outline > 0 || current.textShadow
      items.append(
        StyleCell(
          title: tr("style.effects"),
          isActive: hasEffects,
          popoverKind: .effects
        ) { [weak self] menu in
          menu.addItem(
            MenuCommand(tr("style.background"), checked: current.background) {
              self?.updateStyle { $0.background.toggle() }
            })
          menu.addItem(
            MenuCommand(tr("style.outline"), checked: current.outline > 0) {
              self?.updateStyle { $0.outline = $0.outline > 0 ? 0 : 2 }
            })
          menu.addItem(
            MenuCommand(tr("style.soft_shadow"), checked: current.textShadow) {
              self?.updateStyle { $0.textShadow.toggle() }
            })
        })
      return items
    }
    addRegionCell()
    if tool == .number {
      option(
        tr("style.size"), \.fontSize, [10, 12, 14, 16, 18, 20, 24, 28, 32, 40, 48, 64, 80, 96])
    } else if !(tool.shape && current.filled) && current.region(for: tool) == .standard {
      items += widthCells(current: current)
    }
    option(
      tr("style.opacity_2"), \.opacity, Array(stride(from: 10, through: 100, by: 10)),
      100)
    if tool.shape {
      items.append(
        StyleCell(title: current.filled ? tr("style.solid") : tr("style.outline_2")) {
          [weak self] _ in self?.updateStyle { $0.filled.toggle() }
        })
    }
    if tool == .rounded { option(tr("output.radius"), \.radius, [2, 4, 8, 10, 16, 24, 32, 64]) }
    if tool == .number {
      items.append(
        StyleCell(title: tr("style.start") + " \(nextNumber)") { [weak self] _ in
          guard let self,
            let input = askText(tr("style.first_number"), String(nextNumber)),
            let n = Int(input), (0...9999).contains(n)
          else { return }
          nextNumber = n
          needsDisplay = true
        })
      items.append(
        StyleCell(title: current.square ? "■" : "●") { [weak self] _ in
          self?.updateStyle { $0.square.toggle() }
        })
    } else if !(tool.shape && current.filled) && tool != .highlighter
      && current.region(for: tool) == .standard
    {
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
          StyleCell(title: tr("style.arrow")) { [weak self] menu in
            menu.addItem(NSMenuItem.sectionHeader(title: tr("style.head")))
            for shape in ArrowHead.allCases {
              menu.addItem(
                MenuCommand(shape.label, checked: head == shape) {
                  self?.updateStyle { $0.head = shape }
                })
            }
            menu.addItem(.separator())
            menu.addItem(NSMenuItem.sectionHeader(title: tr("style.direction")))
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
      let more = StyleCell(title: "…") { [weak self] menu in
        for option in overflow {
          if let kind = option.popoverKind, kind != .effects {
            menu.addItem(
              MenuCommand(option.title) {
                guard let self, let rect = self.styleLayout().last?.1 else { return }
                self.toggleStylePopover(kind, at: rect)
              })
            continue
          }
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
    for (cell, rect) in cells {
      if let rgb = cell.rgb {
        let swatch = CGRect(x: rect.minX + 6, y: rect.midY - 8, width: 16, height: 16)
        NSColor(rgb: rgb).setFill()
        NSBezierPath(ovalIn: swatch).fill()
        NSColor.white.withAlphaComponent(0.85).setStroke()
        let ring = NSBezierPath(ovalIn: swatch.insetBy(dx: -0.5, dy: -0.5))
        ring.lineWidth = 1.25
        ring.stroke()

        let chevronAttrs: [NSAttributedString.Key: Any] = [
          .font: NSFont.systemFont(ofSize: 11, weight: .medium),
          .foregroundColor: NSColor.white.withAlphaComponent(0.85),
        ]
        let chevron = "▾"
        let cSize = chevron.size(withAttributes: chevronAttrs)
        chevron.draw(
          at: CGPoint(x: rect.maxX - 4 - cSize.width, y: rect.midY - cSize.height / 2),
          withAttributes: chevronAttrs)
      } else {
        if cell.isActive {
          let activeColor =
            cell.popoverKind == nil
            ? NSColor.systemBlue.withAlphaComponent(0.92)
            : NSColor.systemBlue.withAlphaComponent(0.32)
          activeColor.setFill()
          NSBezierPath(roundedRect: rect.insetBy(dx: 2, dy: 5), xRadius: 6, yRadius: 6).fill()
        }
        let attrs: [NSAttributedString.Key: Any] = [
          .font: cell.labelFont, .foregroundColor: NSColor.white,
        ]
        if cell.maxWidth != nil, cell.title.hasSuffix(" ▾"),
          cell.title.size(withAttributes: attrs).width > rect.width - 14
        {
          let suffix = " ▾"
          let suffixSize = suffix.size(withAttributes: attrs)
          let prefix = String(cell.title.dropLast(2))
          let para = NSMutableParagraphStyle()
          para.lineBreakMode = .byTruncatingTail
          var truncAttrs = attrs
          truncAttrs[.paragraphStyle] = para
          let availW = max(12, rect.width - 14 - suffixSize.width)
          let prefixHeight = ceil(suffixSize.height)
          let prefixRect = CGRect(
            x: rect.minX + 7, y: rect.midY - prefixHeight / 2, width: availW, height: prefixHeight)
          (prefix as NSString).draw(
            with: prefixRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: truncAttrs, context: nil)
          suffix.draw(
            at: CGPoint(x: rect.maxX - 7 - suffixSize.width, y: rect.midY - suffixSize.height / 2),
            withAttributes: attrs)
        } else {
          let size = cell.title.size(withAttributes: attrs)
          cell.title.draw(
            at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
            withAttributes: attrs)
        }
      }
    }
  }
  func pressStyle(at point: CGPoint) -> Bool {
    let cells = styleLayout()
    guard let i = cells.firstIndex(where: { $0.1.contains(point) }) else { return false }
    let cell = cells[i]
    if let kind = cell.0.popoverKind {
      toggleStylePopover(kind, at: cell.1)
      return true
    }
    closeColorPicker()
    let menu = NSMenu()
    cell.0.run(menu)
    if !menu.items.isEmpty {
      menu.popUp(positioning: nil, at: CGPoint(x: cell.1.minX, y: cell.1.minY), in: self)
    }
    if let tv = inlineText?.overlay.textView {
      window?.makeFirstResponder(tv)
    }
    return true
  }
}

import AppKit
import SwiftUI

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
  var bold = false
  var italic = false
  var textShadow = false
  var background = false
  var backgroundRGB = 0xffffff
  var outline: CGFloat = 0
  var outlineRGB = 0
  var square = false
  var color: NSColor { NSColor(rgb: rgb) }

  init(
    rgb: Int = 0xFF3B30,
    opacity: CGFloat = 1,
    width: CGFloat = 3,
    filled: Bool = false,
    strength: CGFloat = 12,
    dash: Stroke = .solid,
    arrow: Arrow = .forward,
    head: ArrowHead? = nil,
    region: MarkRegion? = nil,
    radius: CGFloat = 10,
    magnification: CGFloat = 2,
    fontSize: CGFloat = 20,
    fontName: String = "",
    bold: Bool = false,
    italic: Bool = false,
    textShadow: Bool = false,
    background: Bool = false,
    backgroundRGB: Int = 0xffffff,
    outline: CGFloat = 0,
    outlineRGB: Int = 0,
    square: Bool = false
  ) {
    self.rgb = rgb
    self.opacity = opacity
    self.width = width
    self.filled = filled
    self.strength = strength
    self.dash = dash
    self.arrow = arrow
    self.head = head
    self.region = region
    self.radius = radius
    self.magnification = magnification
    self.fontSize = fontSize
    self.fontName = fontName
    self.bold = bold
    self.italic = italic
    self.textShadow = textShadow
    self.background = background
    self.backgroundRGB = backgroundRGB
    self.outline = outline
    self.outlineRGB = outlineRGB
    self.square = square
  }

  init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    rgb = try c.decodeIfPresent(Int.self, forKey: .rgb) ?? 0xFF3B30
    opacity = try c.decodeIfPresent(CGFloat.self, forKey: .opacity) ?? 1
    width = try c.decodeIfPresent(CGFloat.self, forKey: .width) ?? 3
    filled = try c.decodeIfPresent(Bool.self, forKey: .filled) ?? false
    strength = try c.decodeIfPresent(CGFloat.self, forKey: .strength) ?? 12
    dash = try c.decodeIfPresent(Stroke.self, forKey: .dash) ?? .solid
    arrow = try c.decodeIfPresent(Arrow.self, forKey: .arrow) ?? .forward
    head = try c.decodeIfPresent(ArrowHead.self, forKey: .head)
    region = try c.decodeIfPresent(MarkRegion.self, forKey: .region)
    radius = try c.decodeIfPresent(CGFloat.self, forKey: .radius) ?? 10
    magnification = try c.decodeIfPresent(CGFloat.self, forKey: .magnification) ?? 2
    fontSize = try c.decodeIfPresent(CGFloat.self, forKey: .fontSize) ?? 20
    fontName = try c.decodeIfPresent(String.self, forKey: .fontName) ?? ""
    bold = try c.decodeIfPresent(Bool.self, forKey: .bold) ?? false
    italic = try c.decodeIfPresent(Bool.self, forKey: .italic) ?? false
    textShadow = try c.decodeIfPresent(Bool.self, forKey: .textShadow) ?? false
    background = try c.decodeIfPresent(Bool.self, forKey: .background) ?? false
    backgroundRGB = try c.decodeIfPresent(Int.self, forKey: .backgroundRGB) ?? 0xffffff
    outline = try c.decodeIfPresent(CGFloat.self, forKey: .outline) ?? 0
    outlineRGB = try c.decodeIfPresent(Int.self, forKey: .outlineRGB) ?? 0
    square = try c.decodeIfPresent(Bool.self, forKey: .square) ?? false
  }
}

extension NSColor {
  convenience init(rgb: Int) {
    self.init(
      srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: 1)
  }
}

struct HSBColor: Equatable {
  var h: Double
  var s: Double
  var b: Double

  static func fromRGB(_ rgb: Int) -> HSBColor {
    let r = Double((rgb >> 16) & 0xFF) / 255.0
    let g = Double((rgb >> 8) & 0xFF) / 255.0
    let bl = Double(rgb & 0xFF) / 255.0
    let maxV = max(r, max(g, bl))
    let minV = min(r, min(g, bl))
    let delta = maxV - minV
    var h = 0.0
    if delta > 0 {
      if maxV == r {
        h = ((g - bl) / delta).truncatingRemainder(dividingBy: 6)
      } else if maxV == g {
        h = (bl - r) / delta + 2
      } else {
        h = (r - g) / delta + 4
      }
      h /= 6.0
      if h < 0 { h += 1.0 }
    }
    let s = maxV > 0 ? delta / maxV : 0.0
    return HSBColor(h: h, s: s, b: maxV)
  }

  var rgb: Int {
    let h6 = (h - floor(h)) * 6.0
    let sector = Int(floor(h6)) % 6
    let f = h6 - floor(h6)
    let p = b * (1.0 - s)
    let q = b * (1.0 - s * f)
    let t = b * (1.0 - s * (1.0 - f))
    let (r, g, bl): (Double, Double, Double)
    switch sector {
    case 0: (r, g, bl) = (b, t, p)
    case 1: (r, g, bl) = (q, b, p)
    case 2: (r, g, bl) = (p, b, t)
    case 3: (r, g, bl) = (p, q, b)
    case 4: (r, g, bl) = (t, p, b)
    default: (r, g, bl) = (b, p, q)
    }
    let ri = max(0, min(255, Int((r * 255.0).rounded())))
    let gi = max(0, min(255, Int((g * 255.0).rounded())))
    let bi = max(0, min(255, Int((bl * 255.0).rounded())))
    return (ri << 16) | (gi << 8) | bi
  }

  static func rgb(from color: NSColor) -> Int? {
    guard let srgb = color.usingColorSpace(.sRGB) else { return nil }
    let r = max(0, min(255, Int((srgb.redComponent * 255.0).rounded())))
    let g = max(0, min(255, Int((srgb.greenComponent * 255.0).rounded())))
    let b = max(0, min(255, Int((srgb.blueComponent * 255.0).rounded())))
    return (r << 16) | (g << 8) | b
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
  var lastColor: Int? { (prefs.object(forKey: "lastColor") as? Int) ?? recent.first }
  var recent: [Int] { prefs.array(forKey: "recentColors") as? [Int] ?? [] }
  func remember(_ rgb: Int) {
    prefs.set(rgb, forKey: "lastColor")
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
  var recentFonts: [String] { prefs.stringArray(forKey: "recentFonts") ?? [] }
  func rememberFont(_ family: String) {
    let trimmed = family.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    prefs.set([trimmed] + recentFonts.filter { $0 != trimmed }.prefix(5), forKey: "recentFonts")
  }
  func load(_ tool: AnnotationTool) -> AnnotationStyle {
    if let data = prefs.data(forKey: "style." + tool.rawValue),
      let style = try? JSONDecoder().decode(AnnotationStyle.self, from: data)
    {
      return style
    }
    if tool == .highlighter { return AnnotationStyle(rgb: 0xFFDD00, opacity: 0.4, width: 16) }
    if tool == .text { return AnnotationStyle(rgb: lastColor ?? 0xFF3B30, textShadow: true) }
    return AnnotationStyle(rgb: lastColor ?? 0xFF3B30)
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

struct ScrollStepAccumulator {
  var accumulated: CGFloat = 0

  mutating func steps(
    deltaY: CGFloat, precise: Bool, phase: NSEvent.Phase, momentum: NSEvent.Phase,
    threshold: CGFloat
  ) -> Int {
    guard momentum.isEmpty else {
      accumulated = 0
      return 0
    }
    guard precise else {
      accumulated = 0
      return deltaY == 0 ? 0 : (deltaY > 0 ? 1 : -1)
    }
    if phase == .began { accumulated = 0 }
    accumulated += deltaY
    let stepThreshold = max(1, threshold)
    let count = Int(accumulated / stepThreshold)
    if count != 0 { accumulated -= CGFloat(count) * stepThreshold }
    if phase == .ended || phase == .cancelled { accumulated = 0 }
    return count
  }
}

enum StyleSizeTarget: Equatable {
  case width, fontSize, strength, magnification, radius, opacity

  var threshold: CGFloat {
    switch self {
    case .width: return 10
    case .magnification: return 20
    default: return 12
    }
  }

  func apply(steps: Int, to style: inout AnnotationStyle) -> Bool {
    guard steps != 0 else { return false }
    let original = style
    let direction: CGFloat = steps > 0 ? 1 : -1
    let count = abs(steps)
    switch self {
    case .width:
      style.width = min(64, max(1, (style.width + CGFloat(steps)).rounded()))
    case .fontSize:
      for _ in 0..<count {
        let current = style.fontSize.rounded()
        let delta: CGFloat
        if steps > 0 {
          delta = current < 20 ? 1 : (current < 48 ? 2 : 4)
        } else {
          delta = current <= 20 ? 1 : (current <= 48 ? 2 : 4)
        }
        style.fontSize = min(128, max(8, current + direction * delta))
      }
    case .strength:
      style.strength = min(64, max(2, style.strength + CGFloat(steps) * 2))
    case .magnification:
      style.magnification = min(8, max(2, (style.magnification + CGFloat(steps)).rounded()))
    case .radius:
      style.radius = min(64, max(0, style.radius + CGFloat(steps) * 2))
    case .opacity:
      let stepped = ((style.opacity * 20).rounded() + CGFloat(steps)) / 20
      style.opacity = min(1, max(0.05, stepped))
    }
    return style != original
  }

  func badgeText(for style: AnnotationStyle) -> String {
    switch self {
    case .width:
      return tr("粗细", "粗細", "Width") + " \(Int(style.width.rounded()))"
    case .fontSize:
      return tr("字号", "字級", "Size") + " \(Int(style.fontSize.rounded()))"
    case .strength:
      return tr("强度", "強度", "Strength") + " \(Int(style.strength.rounded()))"
    case .magnification:
      return tr("倍率", "倍率", "Zoom") + " \(Int(style.magnification.rounded()))×"
    case .radius:
      return tr("圆角", "圓角", "Radius") + " \(Int(style.radius.rounded()))"
    case .opacity:
      return tr("不透明度", "不透明度", "Opacity") + " \(Int((style.opacity * 100).rounded()))%"
    }
  }
}

enum StylePopoverKind: Equatable {
  case color, font, effects
}

final class StylePopoverDelegate: NSObject, NSPopoverDelegate {
  var onClose: (() -> Void)?
  func popoverDidClose(_ notification: Notification) {
    onClose?()
  }
}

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

@MainActor final class StyleColorPanelController: NSObject {
  static let shared = StyleColorPanelController()
  private var onChange: ((Int) -> Void)?
  private var active = false

  func show(initialRGB: Int, onChange: @escaping (Int) -> Void) {
    let panel = NSColorPanel.shared
    self.onChange = onChange
    active = true
    panel.showsAlpha = false
    panel.isContinuous = true
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
    panel.color = NSColor(rgb: initialRGB)
    panel.setTarget(self)
    panel.setAction(#selector(colorChanged(_:)))
    panel.orderFront(nil)
  }

  @objc private func colorChanged(_ sender: NSColorPanel) {
    guard active, let rgb = HSBColor.rgb(from: sender.color) else { return }
    onChange?(rgb)
  }

  func close() {
    guard active else { return }
    active = false
    onChange = nil
    let panel = NSColorPanel.shared
    panel.setTarget(nil)
    panel.setAction(nil)
    panel.orderOut(nil)
  }
}

struct StyleColorPickerView: View {
  let recent: [Int]
  let onPreview: (Int) -> Void
  let onCommit: (Int) -> Void
  let onOpenSystemPanel: (Int) -> Void

  @State private var hsb: HSBColor
  @State private var hexInput: String
  @State private var activeRGB: Int

  init(
    initialRGB: Int,
    recent: [Int],
    onPreview: @escaping (Int) -> Void,
    onCommit: @escaping (Int) -> Void,
    onOpenSystemPanel: @escaping (Int) -> Void
  ) {
    self.recent = recent
    self.onPreview = onPreview
    self.onCommit = onCommit
    self.onOpenSystemPanel = onOpenSystemPanel
    _hsb = State(initialValue: HSBColor.fromRGB(initialRGB))
    _hexInput = State(initialValue: String(format: "#%06X", initialRGB))
    _activeRGB = State(initialValue: initialRGB)
  }

  private static let hueColors: [Color] = (0...6).map {
    Color(hue: Double($0) / 6.0, saturation: 1, brightness: 1)
  }

  private func update(hsb next: HSBColor, commit: Bool) {
    hsb = next
    let rgb = next.rgb
    activeRGB = rgb
    hexInput = String(format: "#%06X", rgb)
    if commit {
      onCommit(rgb)
    } else {
      onPreview(rgb)
    }
  }

  private func select(rgb: Int) {
    hsb = HSBColor.fromRGB(rgb)
    activeRGB = rgb
    hexInput = String(format: "#%06X", rgb)
    onCommit(rgb)
  }

  private func commitHexInput() {
    let hex = hexInput.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
    guard hex.count == 6, hex.allSatisfy(\.isHexDigit), let rgb = Int(hex, radix: 16) else {
      hexInput = String(format: "#%06X", activeRGB)
      NSSound.beep()
      return
    }
    select(rgb: rgb)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      GeometryReader { proxy in
        let size = proxy.size
        ZStack(alignment: .topLeading) {
          Color(hue: hsb.h, saturation: 1, brightness: 1)
          LinearGradient(colors: [.white, .clear], startPoint: .leading, endPoint: .trailing)
          LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)

          Circle()
            .strokeBorder(.white, lineWidth: 2)
            .background(Circle().stroke(.black.opacity(0.45), lineWidth: 1))
            .frame(width: 12, height: 12)
            .position(
              x: min(max(0, hsb.s), 1) * size.width,
              y: (1 - min(max(0, hsb.b), 1)) * size.height
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.16), lineWidth: 0.5))
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              let s = min(max(0, value.location.x / max(1, size.width)), 1)
              let b = min(max(0, 1 - value.location.y / max(1, size.height)), 1)
              update(hsb: HSBColor(h: hsb.h, s: s, b: b), commit: false)
            }
            .onEnded { value in
              let s = min(max(0, value.location.x / max(1, size.width)), 1)
              let b = min(max(0, 1 - value.location.y / max(1, size.height)), 1)
              update(hsb: HSBColor(h: hsb.h, s: s, b: b), commit: true)
            }
        )
      }
      .frame(width: 212, height: 132)

      GeometryReader { proxy in
        let width = proxy.size.width
        ZStack(alignment: .leading) {
          LinearGradient(colors: Self.hueColors, startPoint: .leading, endPoint: .trailing)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.5))

          Circle()
            .fill(Color(hue: hsb.h, saturation: 1, brightness: 1))
            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
            .frame(width: 14, height: 14)
            .position(x: min(max(0, hsb.h), 1) * width, y: proxy.size.height / 2)
        }
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              let h = min(max(0, value.location.x / max(1, width)), 1)
              update(hsb: HSBColor(h: h, s: hsb.s, b: hsb.b), commit: false)
            }
            .onEnded { value in
              let h = min(max(0, value.location.x / max(1, width)), 1)
              update(hsb: HSBColor(h: h, s: hsb.s, b: hsb.b), commit: true)
            }
        )
      }
      .frame(width: 212, height: 14)

      HStack(spacing: 8) {
        Circle()
          .fill(Color(nsColor: NSColor(rgb: activeRGB)))
          .overlay(Circle().strokeBorder(.primary.opacity(0.2), lineWidth: 1))
          .frame(width: 22, height: 22)

        TextField("#RRGGBB", text: $hexInput)
          .textFieldStyle(.roundedBorder)
          .font(.system(size: 12, design: .monospaced))
          .onSubmit { commitHexInput() }

        Button {
          onOpenSystemPanel(activeRGB)
        } label: {
          Image(systemName: "paintpalette")
            .font(.system(size: 13))
            .frame(width: 26, height: 22)
        }
        .buttonStyle(.bordered)
        .help(tr("系统颜色面板…", "系統顏色面板…", "System Color Panel…"))
        .accessibilityLabel(tr("系统颜色面板…", "系統顏色面板…", "System Color Panel…"))
      }

      if !recent.isEmpty {
        VStack(alignment: .leading, spacing: 5) {
          Text(tr("最近使用", "最近使用", "Recent"))
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
          HStack(spacing: 7) {
            ForEach(recent.prefix(8), id: \.self) { color in
              Button {
                select(rgb: color)
              } label: {
                ZStack {
                  Circle()
                    .fill(Color(nsColor: NSColor(rgb: color)))
                    .frame(width: 18, height: 18)
                    .overlay(Circle().strokeBorder(.primary.opacity(0.18), lineWidth: 0.75))
                  if color == activeRGB {
                    Circle()
                      .strokeBorder(Color.accentColor, lineWidth: 2)
                      .frame(width: 22, height: 22)
                  }
                }
                .frame(width: 20, height: 22)
              }
              .buttonStyle(.plain)
              .help(String(format: "#%06X", color))
            }
          }
        }
      }
    }
    .padding(12)
    .frame(width: 236)
  }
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
      option(tr("倍率", "倍率", "Zoom"), \.magnification, [2, 3, 4, 6, 8])
      return items
    }
    if tool.filtered {
      addRegionCell()
      option(tr("强度", "強度", "Strength"), \.strength, [2, 4, 6, 8, 12, 16, 24, 32, 48, 64])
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
        tr("字号", "字級", "Size"), \.fontSize, [10, 12, 14, 16, 18, 20, 24, 28, 32, 40, 48, 64, 80, 96])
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
        tr("不透明度", "不透明度", "Opacity %"), \.opacity, Array(stride(from: 10, through: 100, by: 10)),
        100)
      let hasEffects = current.background || current.outline > 0 || current.textShadow
      items.append(
        StyleCell(
          title: tr("效果 ▾", "效果 ▾", "Effects ▾"),
          isActive: hasEffects,
          popoverKind: .effects
        ) { [weak self] menu in
          menu.addItem(
            MenuCommand(tr("背景框", "背景框", "Background"), checked: current.background) {
              self?.updateStyle { $0.background.toggle() }
            })
          menu.addItem(
            MenuCommand(tr("描边", "外框", "Outline"), checked: current.outline > 0) {
              self?.updateStyle { $0.outline = $0.outline > 0 ? 0 : 2 }
            })
          menu.addItem(
            MenuCommand(tr("柔和阴影", "柔和陰影", "Soft Shadow"), checked: current.textShadow) {
              self?.updateStyle { $0.textShadow.toggle() }
            })
        })
      return items
    }
    addRegionCell()
    if tool == .number {
      option(
        tr("字号", "字級", "Size"), \.fontSize, [10, 12, 14, 16, 18, 20, 24, 28, 32, 40, 48, 64, 80, 96])
    } else if !(tool.shape && current.filled) && current.region(for: tool) == .standard {
      items += widthCells(current: current)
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
    if tool == .number {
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
          StyleCell(title: tr("箭头样式 ▾", "箭頭樣式 ▾", "Arrow ▾")) { [weak self] menu in
            menu.addItem(NSMenuItem.sectionHeader(title: tr("形状", "形狀", "Head")))
            for shape in ArrowHead.allCases {
              menu.addItem(
                MenuCommand(shape.label, checked: head == shape) {
                  self?.updateStyle { $0.head = shape }
                })
            }
            menu.addItem(.separator())
            menu.addItem(NSMenuItem.sectionHeader(title: tr("方向", "方向", "Direction")))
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
  var primaryScrollTarget: StyleSizeTarget? {
    let tool = styleTool
    guard barVisible, tool != .move, tool != .redact, tool != .eraser else { return nil }
    let current = style
    switch tool {
    case .loupe:
      return .magnification
    case .mosaic, .blur:
      return .strength
    case .text, .number:
      return .fontSize
    case .rounded where current.filled:
      return .radius
    default:
      if !(tool.shape && current.filled) && current.region(for: tool) == .standard {
        return .width
      }
      return nil
    }
  }
  func adjustStyle(_ target: StyleSizeTarget, steps: Int, showHUD: Bool = true) {
    guard steps != 0 else { return }
    var preview = style
    if target.apply(steps: steps, to: &preview) {
      updateStyle { _ = target.apply(steps: steps, to: &$0) }
    }
    if showHUD {
      let current = style
      let preview: (width: CGFloat, rgb: Int)? =
        target == .width ? (current.width, current.rgb) : nil
      presentSizeHint(target.badgeText(for: current), preview: preview)
    }
  }
  func presentSizeHint(_ text: String, preview: (width: CGFloat, rgb: Int)? = nil) {
    sizeHint = text
    sizeHintPreview = preview
    sizeHintTask?.cancel()
    let task = DispatchWorkItem { [weak self] in
      self?.sizeHint = nil
      self?.sizeHintPreview = nil
      self?.needsDisplay = true
    }
    sizeHintTask = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: task)
    needsDisplay = true
  }
  func clearSizeHint() {
    sizeHintTask?.cancel()
    sizeHintTask = nil
    if sizeHint != nil || sizeHintPreview != nil {
      sizeHint = nil
      sizeHintPreview = nil
      needsDisplay = true
    }
  }
  func drawSizeHint() {
    guard let sizeHint, barVisible else { return }
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 12, weight: .medium),
      .foregroundColor: NSColor.white,
    ]
    let textSize = sizeHint.size(withAttributes: attrs)
    let dotSlot: CGFloat = sizeHintPreview == nil ? 0 : 22
    let width = ceil(textSize.width) + 18 + dotSlot
    let height: CGFloat = 26
    let cx = pointerInside ? cursor.x / scale : bar.midX
    let cy = pointerInside ? cursor.y / scale : bar.maxY
    var y = cy + 18
    if y + height > bounds.height - 4 { y = max(4, cy - height - 18) }
    let rect = CGRect(
      x: max(4, min(bounds.width - width - 4, cx - width / 2)),
      y: max(4, min(bounds.height - height - 4, y)),
      width: width, height: height)
    let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
    NSColor(white: 0.08, alpha: 0.94).setFill()
    path.fill()
    NSColor.white.withAlphaComponent(0.14).setStroke()
    path.lineWidth = 0.5
    path.stroke()
    if let preview = sizeHintPreview {
      let diameter = min(16, max(2, preview.width))
      let dotRect = CGRect(
        x: rect.minX + 9 + (16 - diameter) / 2,
        y: rect.midY - diameter / 2,
        width: diameter, height: diameter)
      NSColor(rgb: preview.rgb).setFill()
      NSBezierPath(ovalIn: dotRect).fill()
      NSColor.white.withAlphaComponent(0.55).setStroke()
      let ring = NSBezierPath(ovalIn: dotRect)
      ring.lineWidth = 0.75
      ring.stroke()
    }
    sizeHint.draw(
      at: CGPoint(x: rect.minX + 9 + dotSlot, y: rect.minY + (height - textSize.height) / 2),
      withAttributes: attrs)
  }
  func chooseTip(_ index: Int, delta: CGFloat = 0) {
    if index < 0 {
      updateStyle { $0.width = min(64, max(1, $0.width + delta)) }
      return
    }
    var tips = palette.tips(styleTool)
    guard tips.widths.indices.contains(index) else { return }
    tips.active = index
    tips.widths[index] = min(64, max(1, tips.widths[index] + delta))
    palette.saveTips(tips, for: styleTool)
    updateStyle { $0.width = tips.widths[index] }
  }
  func widthCells(current: AnnotationStyle) -> [StyleCell] {
    let currentWidth = Int(current.width.rounded())
    return [
      StyleCell(
        title: tr("粗细", "粗細", "Width") + " \(currentWidth) ▾",
        tip: -1,
        scrollTarget: .width
      ) { [weak self] menu in
        for n in [1, 2, 3, 4, 5, 6, 8, 10, 12, 16, 24, 32] {
          menu.addItem(
            MenuCommand("\(n)", checked: n == currentWidth) {
              self?.updateStyle { $0.width = CGFloat(n) }
            })
        }
      }
    ]
  }
}

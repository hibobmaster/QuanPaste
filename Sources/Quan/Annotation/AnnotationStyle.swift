package import AppKit

package struct AnnotationStyle: Codable, Equatable {
  package var rgb = 0xFF3B30
  package var opacity: CGFloat = 1
  package var width: CGFloat = 3
  package var filled = false
  package var strength: CGFloat = 12
  package enum Stroke: String, Codable, CaseIterable { case solid, dashed, dotted }
  package enum Arrow: String, Codable, CaseIterable { case forward, reverse, both }
  package var dash = Stroke.solid
  package var arrow = Arrow.forward
  package var head: ArrowHead?
  package var region: MarkRegion?
  package var radius: CGFloat = 10
  package var magnification: CGFloat = 2
  package var fontSize: CGFloat = 20
  package var fontName = ""
  package var bold = false
  package var italic = false
  package var textShadow = false
  package var background = false
  package var backgroundRGB = 0xffffff
  package var outline: CGFloat = 0
  package var outlineRGB = 0
  package var square = false
  package var color: NSColor { NSColor(rgb: rgb) }

  package init(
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

  package init(from decoder: any Decoder) throws {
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
  init(_ prefs: UserDefaults = AppEnvironment.current.preferences) { self.prefs = prefs }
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

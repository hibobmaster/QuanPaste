import Foundation

enum ImageFormat: String, CaseIterable {
  case png = "PNG"
  case jpeg = "JPEG"
  case webp = "WEBP"

  var ext: String {
    switch self {
    case .png: return "png"
    case .jpeg: return "jpg"
    case .webp: return "webp"
    }
  }
}

enum WebPMode: Equatable {
  case lossless
  case lossy
}

struct ImageExportOptions: Equatable {
  let format: ImageFormat
  let quality: Int
  let webpMode: WebPMode
  let preserveAlpha: Bool

  init?(
    format: ImageFormat = .png,
    quality: Int = 90,
    webpMode: WebPMode = .lossless,
    preserveAlpha: Bool = true
  ) {
    guard (1...100).contains(quality) else { return nil }
    self.format = format
    self.quality = quality
    self.webpMode = webpMode
    self.preserveAlpha = preserveAlpha
  }
}

enum Rules {
  private static let modifierOrder = ["CTRL", "OPT", "SHIFT", "CMD"]

  private static func isSingleAlpha(_ s: String) -> Bool {
    s.count == 1 && s.unicodeScalars.allSatisfy { $0.value >= 65 && $0.value <= 90 }
  }

  private static func isAlphaNumeric(_ s: String) -> Bool {
    s.count == 1
      && s.unicodeScalars.allSatisfy {
        ($0.value >= 65 && $0.value <= 90) || ($0.value >= 48 && $0.value <= 57)
      }
  }

  private static func isFunctionKey(_ s: String) -> Bool {
    guard s.first == "F", let n = Int(s.dropFirst()), String(n) == s.dropFirst() else {
      return false
    }
    return (1...12).contains(n)
  }

  static func parseHotkeys(_ input: String, expectedCount: Int = 5) -> [String]? {
    guard expectedCount > 0 else { return nil }
    let rawItems = input.uppercased().split(separator: ",", omittingEmptySubsequences: false)
    guard rawItems.count == expectedCount else { return nil }
    var parsed: [String] = []
    parsed.reserveCapacity(expectedCount)
    var seen = Set<String>()

    for raw in rawItems {
      let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      let parts = trimmed.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
      guard let key = parts.last else { return nil }
      let mods = Array(parts.dropLast())
      let ordered = modifierOrder.filter { mods.contains($0) }
      guard ordered.count == mods.count else { return nil }

      let normalized: String
      if mods.isEmpty && (key == "OFF" || isSingleAlpha(key)) {
        normalized = key
      } else if isFunctionKey(key) || (isAlphaNumeric(key) && mods.contains { $0 != "SHIFT" }) {
        if ordered == ["OPT"], isSingleAlpha(key) {
          normalized = key
        } else {
          normalized = (ordered + [key]).joined(separator: "+")
        }
      } else {
        return nil
      }

      if normalized != "OFF", !seen.insert(normalized).inserted {
        return nil
      }
      parsed.append(normalized)
    }
    return parsed
  }

  static func shortcutList(text: String, count: Int) -> String? {
    parseHotkeys(text, expectedCount: count)?.joined(separator: ",")
  }

  static func keys(text: String) -> String? {
    parseHotkeys(text)?.joined(separator: ",")
  }

  static func coordinate(position: Double, scale: Double, bound: Double) -> Double {
    min(max(floor(position * scale + 0.5), 0.0), max(bound, 0.0))
  }

  static func retained(count: Int, limit: Int) -> Int {
    max(min(count, limit), 0)
  }

  static func options(format: String, quality: Int, lossy: Bool) -> ImageExportOptions {
    let type = ImageFormat(rawValue: format) ?? .png
    let clampedQuality = (1...100).contains(quality) ? quality : 90
    return ImageExportOptions(
      format: type,
      quality: clampedQuality,
      webpMode: lossy ? .lossy : .lossless,
      preserveAlpha: type != .jpeg
    )!
  }

  static func color(rgb: Int, mode: Int) -> String {
    let r = (rgb >> 16) & 255
    let g = (rgb >> 8) & 255
    let b = rgb & 255
    if mode == 0 {
      return String(format: "#%06X", rgb & 0xFFFFFF)
    }
    if mode == 1 {
      return "rgb(\(r), \(g), \(b))"
    }
    let hi = max(r, g, b)
    let lo = min(r, g, b)
    let delta = Double(hi - lo)
    let hue: Double
    if hi == lo {
      hue = 0.0
    } else if hi == r {
      hue = Double(g - b) / delta
    } else if hi == g {
      hue = Double(b - r) / delta + 2.0
    } else {
      hue = Double(r - g) / delta + 4.0
    }
    let sat = hi == lo ? 0.0 : delta / Double(255 - abs(hi + lo - 255))
    let h = Int((hue + 6.0) * 60.0 + 0.5) % 360
    let s = Int(sat * 100.0 + 0.5)
    let l = Int(Double(hi + lo) / 5.1 + 0.5)
    return "hsl(\(h), \(s)%, \(l)%)"
  }
}

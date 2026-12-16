import AppKit
import SwiftUI

final class SystemFontCatalog: Sendable {
  struct FontEntry: Identifiable, Equatable, Sendable {
    let family: String
    let displayName: String
    var id: String { family }
  }

  static let shared = SystemFontCatalog()

  let families: [FontEntry]
  private let entryByFamily: [String: FontEntry]
  private let entryByDisplayName: [String: FontEntry]

  init(fontManager: NSFontManager = .shared) {
    var entries = [FontEntry]()
    var seen = Set<String>()
    for family in fontManager.availableFontFamilies {
      guard !family.isEmpty, !family.hasPrefix("."), seen.insert(family).inserted else { continue }
      let localized = fontManager.localizedName(forFamily: family, face: nil)
      let display = localized.isEmpty ? family : localized
      entries.append(FontEntry(family: family, displayName: display))
    }
    entries.sort {
      let cmp = $0.displayName.localizedStandardCompare($1.displayName)
      if cmp != .orderedSame { return cmp == .orderedAscending }
      return $0.family.localizedStandardCompare($1.family) == .orderedAscending
    }
    self.families = entries
    self.entryByFamily = Dictionary(uniqueKeysWithValues: entries.map { ($0.family, $0) })
    var byDisplay = [String: FontEntry]()
    for entry in entries where byDisplay[entry.displayName] == nil {
      byDisplay[entry.displayName] = entry
    }
    self.entryByDisplayName = byDisplay
  }

  func search(_ query: String) -> [FontEntry] {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { return families }
    return families.filter {
      $0.displayName.localizedCaseInsensitiveContains(q)
        || $0.family.localizedCaseInsensitiveContains(q)
    }
  }

  func displayName(for storedName: String) -> String {
    if storedName.isEmpty { return tr("text.system") }
    if let entry = entryByFamily[storedName] ?? entryByDisplayName[storedName] {
      return entry.displayName
    }
    if let legacy = NSFont(name: storedName, size: 14), let family = legacy.familyName,
      let entry = entryByFamily[family]
    {
      return entry.displayName
    }
    let localized = NSFontManager.shared.localizedName(forFamily: storedName, face: nil)
    return localized.isEmpty ? storedName : localized
  }

  func previewFont(family: String, size: CGFloat = 13) -> NSFont {
    if family.isEmpty { return NSFont.systemFont(ofSize: size, weight: .regular) }
    return resolveFont(family: family, size: size, bold: false, italic: false)
  }

  func font(for style: AnnotationStyle, size: CGFloat, isNumber: Bool = false) -> NSFont {
    if isNumber { return NSFont.boldSystemFont(ofSize: size) }
    return resolveFont(
      family: style.fontName, size: size, bold: style.bold, italic: style.italic)
  }

  private func resolveFont(family: String, size: CGFloat, bold: Bool, italic: Bool) -> NSFont {
    let clamped = max(1, size)
    let manager = NSFontManager.shared
    if family.isEmpty {
      let base = NSFont.systemFont(ofSize: clamped, weight: bold ? .bold : .regular)
      return applyItalicIfNeeded(base, size: clamped, wantItalic: italic, manager: manager)
    }

    var resolvedFamily = family
    if (manager.availableMembers(ofFontFamily: resolvedFamily) ?? []).isEmpty {
      if let entry = entryByDisplayName[resolvedFamily] {
        resolvedFamily = entry.family
      } else if let legacy = NSFont(name: resolvedFamily, size: clamped) {
        if !bold && !italic { return legacy }
        if let legacyFamily = legacy.familyName,
          !(manager.availableMembers(ofFontFamily: legacyFamily) ?? []).isEmpty
        {
          resolvedFamily = legacyFamily
        } else {
          var converted = legacy
          if bold { converted = manager.convert(converted, toHaveTrait: .boldFontMask) }
          return applyItalicIfNeeded(converted, size: clamped, wantItalic: italic, manager: manager)
        }
      }
    }

    if let members = manager.availableMembers(ofFontFamily: resolvedFamily), !members.isEmpty,
      let font = pickMember(from: members, size: clamped, bold: bold, italic: italic)
    {
      return applyItalicIfNeeded(font, size: clamped, wantItalic: italic, manager: manager)
    }

    let fallback = NSFont.systemFont(ofSize: clamped, weight: bold ? .bold : .regular)
    return applyItalicIfNeeded(fallback, size: clamped, wantItalic: italic, manager: manager)
  }

  private func pickMember(
    from members: [[Any]], size: CGFloat, bold: Bool, italic: Bool
  ) -> NSFont? {
    struct Candidate {
      let psName: String
      let weight: Int
      let isItalic: Bool
      let isNarrow: Bool
    }
    let candidates: [Candidate] = members.compactMap { member in
      guard member.count >= 4, let psName = member[0] as? String else { return nil }
      let weight = (member[2] as? NSNumber)?.intValue ?? 5
      let rawTraits = (member[3] as? NSNumber)?.uintValue ?? 0
      let traits = NSFontTraitMask(rawValue: rawTraits)
      return Candidate(
        psName: psName,
        weight: weight,
        isItalic: traits.contains(.italicFontMask),
        isNarrow: traits.contains(.condensedFontMask) || traits.contains(.narrowFontMask)
      )
    }
    guard !candidates.isEmpty else { return nil }
    let hasItalicFace = candidates.contains { $0.isItalic }
    let best = candidates.min { a, b in
      func score(_ c: Candidate) -> (Int, Int, Int, Int) {
        let italicPenalty: Int
        if italic {
          italicPenalty = (hasItalicFace && !c.isItalic) ? 1 : 0
        } else {
          italicPenalty = c.isItalic ? 1 : 0
        }
        let weightPenalty: Int
        if bold {
          if c.weight >= 7 {
            weightPenalty = abs(c.weight - 9)
          } else {
            weightPenalty = 20 + (9 - c.weight)
          }
        } else {
          weightPenalty = abs(c.weight - 5)
        }
        let narrowPenalty = c.isNarrow ? 1 : 0
        return (italicPenalty, weightPenalty, narrowPenalty, c.psName.count)
      }
      return score(a) < score(b)
    }
    guard let chosen = best else { return nil }
    return NSFont(name: chosen.psName, size: size)
  }

  private func applyItalicIfNeeded(
    _ font: NSFont, size: CGFloat, wantItalic: Bool, manager: NSFontManager
  ) -> NSFont {
    guard wantItalic else { return font }
    if manager.traits(of: font).contains(.italicFontMask) { return font }
    let converted = manager.convert(font, toHaveTrait: .italicFontMask)
    if manager.traits(of: converted).contains(.italicFontMask) { return converted }
    let oblique = AffineTransform(m11: size, m12: 0, m21: 0.22 * size, m22: size, tX: 0, tY: 0)
    return NSFont(descriptor: font.fontDescriptor, textTransform: oblique) ?? font
  }
}

extension NSAttributedString.Key {
  static let quanBold = NSAttributedString.Key("QuanPaste.bold")
  static let quanItalic = NSAttributedString.Key("QuanPaste.italic")
}

enum TextTrait {
  case bold, italic
}

enum TextLayout {
  static func paragraphStyle() -> NSParagraphStyle {
    let p = NSMutableParagraphStyle()
    p.alignment = .left
    p.lineBreakMode = .byClipping
    return p
  }

  static func attributes(for style: AnnotationStyle, scale: CGFloat) -> [NSAttributedString.Key: Any] {
    let font = SystemFontCatalog.shared.font(for: style, size: style.fontSize * scale)
    return [
      .font: font,
      .foregroundColor: style.color,
      .paragraphStyle: paragraphStyle(),
    ]
  }

  static func attributedString(
    for text: String,
    style: AnnotationStyle,
    runs: [TextStyleRun]? = nil,
    scale: CGFloat
  ) -> NSAttributedString {
    let para = paragraphStyle()
    let nsText = text as NSString
    let totalLen = nsText.length
    let attr = NSMutableAttributedString(string: text)
    guard totalLen > 0 else { return attr }

    let normalized = TextStyleRun.normalized(
      runs, length: totalLen, defaultBold: style.bold, defaultItalic: style.italic)
    for run in normalized {
      var runStyle = style
      runStyle.bold = run.bold
      runStyle.italic = run.italic
      let font = SystemFontCatalog.shared.font(for: runStyle, size: style.fontSize * scale)
      let runAttrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: style.color,
        .paragraphStyle: para,
        .quanBold: run.bold,
        .quanItalic: run.italic,
      ]
      attr.setAttributes(runAttrs, range: NSRange(location: run.location, length: run.length))
    }
    return attr
  }

  private static func makeLayout(
    for text: String, style: AnnotationStyle, runs: [TextStyleRun]? = nil
  ) -> (
    storage: NSTextStorage, layoutManager: OutlinedTextLayoutManager, container: NSTextContainer,
    logicalSize: CGSize
  ) {
    let attr = attributedString(for: text, style: style, runs: runs, scale: 1)
    let storage = NSTextStorage(attributedString: attr)
    let lm = OutlinedTextLayoutManager()
    storage.addLayoutManager(lm)
    let container = NSTextContainer(
      size: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    container.widthTracksTextView = false
    lm.addTextContainer(container)
    lm.ensureLayout(for: container)
    var used = lm.usedRect(for: container)
    if !lm.extraLineFragmentRect.isEmpty {
      used = used.union(lm.extraLineFragmentUsedRect)
    }
    let logicalSize = CGSize(width: ceil(used.width), height: ceil(used.height))
    return (storage, lm, container, logicalSize)
  }

  static func singleLineHeight(for style: AnnotationStyle, scale: CGFloat) -> CGFloat {
    let (_, _, _, logicalSize) = makeLayout(for: "Ag", style: style, runs: nil)
    return max(1, logicalSize.height) * scale
  }

  static func textSize(
    of text: String, style: AnnotationStyle, runs: [TextStyleRun]? = nil, scale: CGFloat
  ) -> CGSize {
    guard !text.isEmpty else {
      return CGSize(width: 0, height: singleLineHeight(for: style, scale: scale))
    }
    let (_, _, _, logicalSize) = makeLayout(for: text, style: style, runs: runs)
    return CGSize(width: logicalSize.width * scale, height: max(1, logicalSize.height) * scale)
  }

  static func backgroundInsets(for style: AnnotationStyle, scale: CGFloat)
    -> (x: CGFloat, y: CGFloat, radius: CGFloat)
  {
    let x = max(6, style.fontSize * 0.42).rounded() * scale
    let y = max(4, style.fontSize * 0.24).rounded() * scale
    let r = max(4, style.fontSize * 0.28).rounded() * scale
    return (x, y, r)
  }

  static func textRect(
    origin: CGPoint, text: String, style: AnnotationStyle, runs: [TextStyleRun]? = nil,
    scale: CGFloat
  ) -> CGRect {
    CGRect(origin: origin, size: textSize(of: text, style: style, runs: runs, scale: scale))
  }

  static func outerBounds(
    origin: CGPoint, text: String, style: AnnotationStyle, runs: [TextStyleRun]? = nil,
    scale: CGFloat
  ) -> CGRect {
    let r = textRect(origin: origin, text: text, style: style, runs: runs, scale: scale)
    guard style.background else { return r }
    let insets = backgroundInsets(for: style, scale: scale)
    return r.insetBy(dx: -insets.x, dy: -insets.y)
  }

  static func drawText(
    _ text: String, in textRect: CGRect, style: AnnotationStyle, runs: [TextStyleRun]? = nil,
    scale: CGFloat, context c: CGContext
  ) {
    let useLayer = style.opacity < 1
    if useLayer {
      c.beginTransparencyLayer(auxiliaryInfo: nil)
      c.setAlpha(1)
    }
    defer { if useLayer { c.endTransparencyLayer() } }

    if style.background {
      let insets = backgroundInsets(for: style, scale: scale)
      let pillRect = textRect.insetBy(dx: -insets.x, dy: -insets.y)
      let pillPath = CGPath(
        roundedRect: pillRect, cornerWidth: insets.radius, cornerHeight: insets.radius,
        transform: nil)
      c.saveGState()
      if style.textShadow {
        c.setShadow(
          offset: CGSize(width: 0, height: -2 * scale),
          blur: 6 * scale,
          color: NSColor.black.withAlphaComponent(0.28).cgColor)
      }
      c.setFillColor(NSColor(rgb: style.backgroundRGB).cgColor)
      c.addPath(pillPath)
      c.fillPath()
      c.restoreGState()
    }

    guard !text.isEmpty, scale > 0 else { return }

    c.saveGState()
    c.translateBy(x: textRect.minX, y: textRect.maxY)
    c.scaleBy(x: scale, y: -scale)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    defer {
      NSGraphicsContext.restoreGraphicsState()
      c.restoreGState()
    }

    let (storage, lm, tc, _) = makeLayout(for: text, style: style, runs: runs)
    withExtendedLifetime(storage) {
      lm.outlineWidth = style.outline
      lm.outlineColor = NSColor(rgb: style.outlineRGB)
      lm.textShadowEnabled = !style.background && style.textShadow
      lm.shadowOffset = CGSize(width: 0, height: -1.5 * scale)
      lm.shadowBlur = max(2.5, style.fontSize * 0.16) * scale
      let glyphRange = lm.glyphRange(for: tc)
      lm.drawGlyphs(forGlyphRange: glyphRange, at: .zero)
    }
  }
}


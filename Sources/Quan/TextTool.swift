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
    if storedName.isEmpty { return tr("系统字体", "系統字體", "System") }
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

struct StyleFontPickerView: View {
  let selectedFontName: String
  let recentFonts: [String]
  let onSelect: (String) -> Void

  @State private var query = ""
  @State private var currentFontName: String

  init(selectedFontName: String, recentFonts: [String], onSelect: @escaping (String) -> Void) {
    self.selectedFontName = selectedFontName
    self.recentFonts = recentFonts
    self.onSelect = onSelect
    _currentFontName = State(initialValue: selectedFontName)
  }

  private var filteredFamilies: [SystemFontCatalog.FontEntry] {
    SystemFontCatalog.shared.search(query)
  }

  private var recentEntries: [SystemFontCatalog.FontEntry] {
    guard query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
    return recentFonts.map { family in
      SystemFontCatalog.FontEntry(
        family: family,
        displayName: SystemFontCatalog.shared.displayName(for: family))
    }
  }

  private func isSelected(_ family: String) -> Bool {
    if family.isEmpty { return currentFontName.isEmpty }
    if currentFontName == family { return true }
    if let resolved = NSFont(name: currentFontName, size: 14)?.familyName {
      return resolved == family
    }
    return false
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass")
          .font(.system(size: 12))
          .foregroundStyle(.secondary)
        TextField(tr("搜索字体…", "搜尋字體…", "Search fonts…"), text: $query)
          .textFieldStyle(.plain)
          .font(.system(size: 12.5))
        if !query.isEmpty {
          Button {
            query = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
              .font(.system(size: 12))
              .foregroundStyle(.secondary)
          }
          .buttonStyle(.plain)
        }
      }
      .padding(.horizontal, 9)
      .padding(.vertical, 6)
      .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
      .padding(10)

      Divider()

      ScrollView {
        LazyVStack(alignment: .leading, spacing: 2) {
          if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fontRow(
              family: "",
              displayName: tr("系统字体", "系統字體", "System"),
              subtitle: nil
            )

            if !recentEntries.isEmpty {
              sectionHeader(tr("最近使用", "最近使用", "Recent"))
              ForEach(recentEntries) { entry in
                fontRow(
                  family: entry.family,
                  displayName: entry.displayName,
                  subtitle: entry.displayName != entry.family ? entry.family : nil
                )
              }
            }

            sectionHeader(tr("全部系统字体", "全部系統字體", "All System Fonts"))
          }

          if filteredFamilies.isEmpty {
            Text(tr("未找到匹配字体", "找不到符合的字體", "No matching fonts"))
              .font(.system(size: 12))
              .foregroundStyle(.secondary)
              .frame(maxWidth: .infinity, alignment: .center)
              .padding(.vertical, 24)
          } else {
            ForEach(filteredFamilies) { entry in
              fontRow(
                family: entry.family,
                displayName: entry.displayName,
                subtitle: entry.displayName != entry.family ? entry.family : nil
              )
            }
          }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
      }
      .frame(height: 292)
    }
    .frame(width: 264)
  }

  private func sectionHeader(_ title: String) -> some View {
    Text(title)
      .font(.system(size: 11, weight: .semibold))
      .foregroundStyle(.secondary)
      .padding(.horizontal, 8)
      .padding(.top, 8)
      .padding(.bottom, 2)
  }

  private func fontRow(family: String, displayName: String, subtitle: String?) -> some View {
    let active = isSelected(family)
    return Button {
      currentFontName = family
      onSelect(family)
    } label: {
      HStack(spacing: 8) {
        Image(systemName: "checkmark")
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(Color.accentColor)
          .opacity(active ? 1 : 0)
          .frame(width: 12)
        VStack(alignment: .leading, spacing: 1) {
          Text(displayName)
            .font(Font(SystemFontCatalog.shared.previewFont(family: family, size: 13)))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .truncationMode(.tail)
          if let subtitle {
            Text(subtitle)
              .font(.system(size: 10.5))
              .foregroundStyle(.secondary)
              .lineLimit(1)
              .truncationMode(.tail)
          }
        }
        Spacer(minLength: 4)
      }
      .padding(.horizontal, 6)
      .padding(.vertical, 5)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        active ? Color.accentColor.opacity(0.14) : Color.clear,
        in: RoundedRectangle(cornerRadius: 6)
      )
      .contentShape(RoundedRectangle(cornerRadius: 6))
    }
    .buttonStyle(.plain)
  }
}

struct StyleTextEffectsView: View {
  private enum ColorTarget {
    case background, outline
    var title: String {
      switch self {
      case .background: return tr("背景颜色", "背景顏色", "Background Color")
      case .outline: return tr("描边颜色", "外框顏色", "Outline Color")
      }
    }
  }

  private static let quickSwatches = [0xFFFFFF, 0x000000, 0xFF3B30, 0xFFCC00, 0x007AFF, 0x34C759]
  private static let outlineWidths = [1, 2, 3, 4, 6, 8]

  let recentColors: [Int]
  let onUpdate: ((inout AnnotationStyle) -> Void) -> Void
  let onRememberColor: (Int) -> Void
  let onOpenSystemPanel: (Int, @escaping (Int) -> Void) -> Void

  @State private var style: AnnotationStyle
  @State private var pickingColorFor: ColorTarget?

  init(
    initialStyle: AnnotationStyle,
    recentColors: [Int],
    onUpdate: @escaping ((inout AnnotationStyle) -> Void) -> Void,
    onRememberColor: @escaping (Int) -> Void,
    onOpenSystemPanel: @escaping (Int, @escaping (Int) -> Void) -> Void
  ) {
    self.recentColors = recentColors
    self.onUpdate = onUpdate
    self.onRememberColor = onRememberColor
    self.onOpenSystemPanel = onOpenSystemPanel
    _style = State(initialValue: initialStyle)
  }

  private func mutate(_ edit: @escaping (inout AnnotationStyle) -> Void) {
    edit(&style)
    onUpdate(edit)
  }

  var body: some View {
    if let target = pickingColorFor {
      let initial = target == .background ? style.backgroundRGB : style.outlineRGB
      VStack(spacing: 0) {
        HStack(spacing: 6) {
          Button {
            pickingColorFor = nil
          } label: {
            HStack(spacing: 3) {
              Image(systemName: "chevron.left")
                .font(.system(size: 11, weight: .semibold))
              Text(tr("返回", "返回", "Back"))
                .font(.system(size: 12))
            }
          }
          .buttonStyle(.plain)
          Spacer()
          Text(target.title)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 2)

        StyleColorPickerView(
          initialRGB: initial,
          recent: recentColors,
          onPreview: { rgb in
            mutate {
              if target == .background {
                $0.background = true
                $0.backgroundRGB = rgb
              } else {
                if $0.outline <= 0 { $0.outline = 2 }
                $0.outlineRGB = rgb
              }
            }
          },
          onCommit: { rgb in
            onRememberColor(rgb)
            mutate {
              if target == .background {
                $0.background = true
                $0.backgroundRGB = rgb
              } else {
                if $0.outline <= 0 { $0.outline = 2 }
                $0.outlineRGB = rgb
              }
            }
          },
          onOpenSystemPanel: { rgb in
            onOpenSystemPanel(rgb) { picked in
              onRememberColor(picked)
              mutate {
                if target == .background {
                  $0.background = true
                  $0.backgroundRGB = picked
                } else {
                  if $0.outline <= 0 { $0.outline = 2 }
                  $0.outlineRGB = picked
                }
              }
            }
          }
        )
      }
      .frame(width: 248)
    } else {
      VStack(alignment: .leading, spacing: 12) {
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Text(tr("背景框", "背景框", "Background"))
              .font(.system(size: 12.5, weight: .medium))
            Spacer()
            Toggle(
              "",
              isOn: Binding(
                get: { style.background },
                set: { enabled in mutate { $0.background = enabled } }
              )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
          }

          if style.background {
            swatchRow(selectedRGB: style.backgroundRGB) { rgb in
              onRememberColor(rgb)
              mutate { $0.backgroundRGB = rgb }
            } onCustom: {
              pickingColorFor = .background
            }
          }
        }

        Divider()

        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Text(tr("描边", "外框", "Outline"))
              .font(.system(size: 12.5, weight: .medium))
            Spacer()
            Toggle(
              "",
              isOn: Binding(
                get: { style.outline > 0 },
                set: { enabled in
                  mutate {
                    if enabled {
                      if $0.outline <= 0 { $0.outline = 2 }
                    } else {
                      $0.outline = 0
                    }
                  }
                }
              )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
          }

          if style.outline > 0 {
            HStack(spacing: 4) {
              ForEach(Self.outlineWidths, id: \.self) { w in
                let active = Int(style.outline.rounded()) == w
                Button {
                  mutate { $0.outline = CGFloat(w) }
                } label: {
                  Text("\(w)")
                    .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? Color.white : Color.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
                    .background(
                      active ? Color.accentColor : Color.primary.opacity(0.08),
                      in: RoundedRectangle(cornerRadius: 5)
                    )
                }
                .buttonStyle(.plain)
              }
            }

            swatchRow(selectedRGB: style.outlineRGB) { rgb in
              onRememberColor(rgb)
              mutate { $0.outlineRGB = rgb }
            } onCustom: {
              pickingColorFor = .outline
            }
          }
        }

        Divider()

        HStack {
          Text(tr("柔和阴影", "柔和陰影", "Soft Shadow"))
            .font(.system(size: 12.5, weight: .medium))
          Spacer()
          Toggle(
            "",
            isOn: Binding(
              get: { style.textShadow },
              set: { enabled in mutate { $0.textShadow = enabled } }
            )
          )
          .labelsHidden()
          .toggleStyle(.switch)
          .controlSize(.small)
        }
      }
      .padding(12)
      .frame(width: 248)
    }
  }

  private func swatchRow(
    selectedRGB: Int, onPick: @escaping (Int) -> Void, onCustom: @escaping () -> Void
  ) -> some View {
    HStack(spacing: 7) {
      ForEach(Self.quickSwatches, id: \.self) { rgb in
        Button {
          onPick(rgb)
        } label: {
          ZStack {
            Circle()
              .fill(Color(nsColor: NSColor(rgb: rgb)))
              .frame(width: 18, height: 18)
              .overlay(Circle().strokeBorder(.primary.opacity(0.22), lineWidth: 0.75))
            if rgb == selectedRGB {
              Circle()
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .frame(width: 22, height: 22)
            }
          }
          .frame(width: 22, height: 22)
        }
        .buttonStyle(.plain)
      }
      Spacer(minLength: 2)
      Button(action: onCustom) {
        HStack(spacing: 4) {
          Circle()
            .fill(Color(nsColor: NSColor(rgb: selectedRGB)))
            .frame(width: 12, height: 12)
            .overlay(Circle().strokeBorder(.primary.opacity(0.25), lineWidth: 0.75))
          Image(systemName: "slider.horizontal.3")
            .font(.system(size: 11))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
      }
      .buttonStyle(.plain)
      .help(tr("自定义颜色…", "自訂顏色…", "Custom color…"))
    }
  }
}

final class OutlinedTextLayoutManager: NSLayoutManager {
  var outlineWidth: CGFloat = 0
  var outlineColor: NSColor = .black
  var textShadowEnabled = false
  var shadowOffset: CGSize = .zero
  var shadowBlur: CGFloat = 0

  override func showCGGlyphs(
    _ glyphs: UnsafePointer<CGGlyph>,
    positions: UnsafePointer<CGPoint>,
    count: Int,
    font: NSFont,
    textMatrix: CGAffineTransform,
    attributes: [NSAttributedString.Key: Any] = [:],
    in cgContext: CGContext
  ) {
    cgContext.saveGState()
    defer { cgContext.restoreGState() }

    if textShadowEnabled {
      cgContext.setShadow(
        offset: shadowOffset, blur: shadowBlur,
        color: NSColor.black.withAlphaComponent(0.48).cgColor)
    }

    if outlineWidth > 0 {
      cgContext.setLineJoin(.round)
      cgContext.setLineCap(.round)
      let pct = (2.0 * outlineWidth) / max(1, font.pointSize) * 100.0
      var strokeAttrs = attributes
      strokeAttrs[.strokeWidth] = pct
      strokeAttrs[.strokeColor] = outlineColor
      super.showCGGlyphs(
        glyphs, positions: positions, count: count, font: font,
        textMatrix: textMatrix, attributes: strokeAttrs, in: cgContext)
      if textShadowEnabled {
        cgContext.setShadow(offset: .zero, blur: 0, color: nil)
      }
    }

    super.showCGGlyphs(
      glyphs, positions: positions, count: count, font: font,
      textMatrix: textMatrix, attributes: attributes, in: cgContext)
  }
}

final class InlineTextView: NSTextView {
  var onTextChange: (() -> Void)?
  var onSelectionChange: (() -> Void)?
  var onCommit: (() -> Void)?
  var onEscape: (() -> Void)?
  var onToggleBold: (() -> Void)?
  var onToggleItalic: (() -> Void)?
  var onStepFontSize: ((Int) -> Void)?

  override func didChangeText() {
    super.didChangeText()
    onTextChange?()
  }

  override func setSelectedRanges(
    _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool
  ) {
    super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
    if !stillSelectingFlag {
      onSelectionChange?()
    }
  }

  override func paste(_ sender: Any?) {
    pasteAsPlainText(sender)
  }

  override func keyDown(with event: NSEvent) {
    if hasMarkedText() {
      super.keyDown(with: event)
      return
    }
    let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
    switch Int(event.keyCode) {
    case 53:
      onEscape?()
      return
    case 36, 76:
      if mods == .command {
        onCommit?()
        return
      }
      if mods.isEmpty || mods == .shift {
        insertNewline(nil)
        return
      }
    case 11 where mods == .command:
      onToggleBold?()
      return
    case 34 where mods == .command:
      onToggleItalic?()
      return
    case 24 where mods == .command || mods == [.command, .shift]:
      onStepFontSize?(1)
      return
    case 27 where mods == .command:
      onStepFontSize?(-1)
      return
    default:
      break
    }
    super.keyDown(with: event)
  }
}

final class InlineTextOverlayView: NSView {
  let textView: InlineTextView
  let layoutManager: OutlinedTextLayoutManager
  private(set) var style = AnnotationStyle()
  private var effectiveScale: CGFloat = 1
  private let borderMargin: CGFloat = 8
  private var draggingBorder = false
  private var lastDragPoint = CGPoint.zero
  private var measuredTextWidth: CGFloat = 0

  var onTextChange: (() -> Void)?
  var onSelectionChange: (() -> Void)?
  var onCommit: (() -> Void)?
  var onEscape: (() -> Void)?
  var onToggleBold: (() -> Void)?
  var onToggleItalic: (() -> Void)?
  var onStepFontSize: ((Int) -> Void)?
  var onDragMove: ((CGPoint) -> Void)?

  override var acceptsFirstResponder: Bool { false }

  override init(frame frameRect: NSRect) {
    let storage = NSTextStorage()
    let lm = OutlinedTextLayoutManager()
    storage.addLayoutManager(lm)
    let container = NSTextContainer(
      size: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    container.widthTracksTextView = false
    lm.addTextContainer(container)

    let tv = InlineTextView(frame: .zero, textContainer: container)
    tv.isRichText = true
    tv.importsGraphics = false
    tv.drawsBackground = false
    tv.allowsUndo = true
    tv.usesFontPanel = false
    tv.usesRuler = false
    tv.isAutomaticQuoteSubstitutionEnabled = false
    tv.isAutomaticDashSubstitutionEnabled = false
    tv.isAutomaticSpellingCorrectionEnabled = false
    tv.textContainerInset = .zero
    tv.isHorizontallyResizable = false
    tv.isVerticallyResizable = false
    tv.insertionPointColor = NSColor.white

    self.layoutManager = lm
    self.textView = tv
    super.init(frame: frameRect)
    wantsLayer = true
    addSubview(tv)

    tv.onTextChange = { [weak self] in self?.onTextChange?() }
    tv.onSelectionChange = { [weak self] in self?.onSelectionChange?() }
    tv.onCommit = { [weak self] in self?.onCommit?() }
    tv.onEscape = { [weak self] in self?.onEscape?() }
    tv.onToggleBold = { [weak self] in self?.onToggleBold?() }
    tv.onToggleItalic = { [weak self] in self?.onToggleItalic?() }
    tv.onStepFontSize = { [weak self] delta in self?.onStepFontSize?(delta) }
  }

  required init?(coder: NSCoder) { fatalError() }

  var currentText: String { textView.string }

  private func makeAttributes(bold: Bool, italic: Bool) -> [NSAttributedString.Key: Any] {
    var runStyle = style
    runStyle.bold = bold
    runStyle.italic = italic
    let font = SystemFontCatalog.shared.font(
      for: runStyle, size: style.fontSize * effectiveScale)
    return [
      .font: font,
      .foregroundColor: style.color,
      .paragraphStyle: TextLayout.paragraphStyle(),
      .quanBold: bold,
      .quanItalic: italic,
    ]
  }

  private func applyVisualStyle() {
    textView.insertionPointColor = style.background
      ? ((NSColor(rgb: style.backgroundRGB).usingColorSpace(.sRGB)?.brightnessComponent ?? 1) > 0.5
        ? NSColor.black : NSColor.white)
      : style.color
    textView.defaultParagraphStyle = TextLayout.paragraphStyle()

    layoutManager.outlineWidth = style.outline * effectiveScale
    layoutManager.outlineColor = NSColor(rgb: style.outlineRGB)
    layoutManager.textShadowEnabled = !style.background && style.textShadow
    layoutManager.shadowOffset = CGSize(width: 0, height: -1.5 * effectiveScale)
    layoutManager.shadowBlur = max(2.5, style.fontSize * 0.16) * effectiveScale
    if let storage = textView.textStorage, storage.length > 0 {
      layoutManager.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: storage.length))
    }
    textView.alphaValue = style.opacity
    needsDisplay = true
    textView.needsDisplay = true
  }

  func setInitialContent(
    text: String, style: AnnotationStyle, runs: [TextStyleRun]?, effectiveScale: CGFloat
  ) {
    self.style = style
    self.effectiveScale = max(0.05, effectiveScale)
    let attr = TextLayout.attributedString(
      for: text, style: style, runs: runs, scale: self.effectiveScale)
    textView.textStorage?.setAttributedString(attr)
    let len = (text as NSString).length
    if len > 0, let storage = textView.textStorage {
      let endBold = (storage.attribute(.quanBold, at: len - 1, effectiveRange: nil) as? Bool) ?? style.bold
      let endItalic =
        (storage.attribute(.quanItalic, at: len - 1, effectiveRange: nil) as? Bool) ?? style.italic
      textView.typingAttributes = makeAttributes(bold: endBold, italic: endItalic)
    } else {
      textView.typingAttributes = makeAttributes(bold: style.bold, italic: style.italic)
    }
    textView.setSelectedRange(NSRange(location: len, length: 0))
    applyVisualStyle()
  }

  func apply(style: AnnotationStyle, effectiveScale: CGFloat) {
    self.style = style
    self.effectiveScale = max(0.05, effectiveScale)
    let sel = textView.selectedRange()
    let marked = textView.hasMarkedText() ? textView.markedRange() : NSRange(location: NSNotFound, length: 0)
    if let storage = textView.textStorage, storage.length > 0, marked.location == NSNotFound {
      storage.beginEditing()
      let fullRange = NSRange(location: 0, length: storage.length)
      storage.enumerateAttributes(in: fullRange, options: []) { attrs, range, _ in
        let b = (attrs[.quanBold] as? Bool) ?? style.bold
        let it = (attrs[.quanItalic] as? Bool) ?? style.italic
        storage.setAttributes(makeAttributes(bold: b, italic: it), range: range)
      }
      storage.endEditing()
      let clampedLoc = min(sel.location, storage.length)
      let clampedLen = min(sel.length, storage.length - clampedLoc)
      textView.setSelectedRange(NSRange(location: clampedLoc, length: clampedLen))
    }

    let typBold = (textView.typingAttributes[.quanBold] as? Bool) ?? style.bold
    let typItalic = (textView.typingAttributes[.quanItalic] as? Bool) ?? style.italic
    textView.typingAttributes = makeAttributes(bold: typBold, italic: typItalic)
    applyVisualStyle()
  }

  func activeTraits() -> (bold: Bool, italic: Bool) {
    let sel = textView.selectedRange()
    if sel.length > 0, let storage = textView.textStorage, storage.length > 0 {
      let loc = min(sel.location, storage.length)
      let len = min(sel.length, storage.length - loc)
      if len > 0 {
        var allBold = true
        var allItalic = true
        storage.enumerateAttributes(in: NSRange(location: loc, length: len), options: []) {
          attrs, _, _ in
          if ((attrs[.quanBold] as? Bool) ?? style.bold) == false { allBold = false }
          if ((attrs[.quanItalic] as? Bool) ?? style.italic) == false { allItalic = false }
        }
        return (allBold, allItalic)
      }
    }
    let typBold = (textView.typingAttributes[.quanBold] as? Bool) ?? style.bold
    let typItalic = (textView.typingAttributes[.quanItalic] as? Bool) ?? style.italic
    return (typBold, typItalic)
  }

  /// Toggles bold or italic for the current selection or caret typing attributes.
  /// Returns `true` when the editor is empty and the default tool style itself was toggled.
  func toggleTrait(_ trait: TextTrait) -> Bool {
    let sel = textView.selectedRange()
    let totalLen = textView.textStorage?.length ?? 0
    if sel.length > 0, let storage = textView.textStorage, totalLen > 0 {
      let current = activeTraits()
      let newValue = !(trait == .bold ? current.bold : current.italic)
      let loc = min(sel.location, totalLen)
      let len = min(sel.length, totalLen - loc)
      let targetRange = NSRange(location: loc, length: len)
      storage.beginEditing()
      storage.enumerateAttributes(in: targetRange, options: []) { attrs, range, _ in
        let oldB = (attrs[.quanBold] as? Bool) ?? style.bold
        let oldI = (attrs[.quanItalic] as? Bool) ?? style.italic
        let b = trait == .bold ? newValue : oldB
        let it = trait == .italic ? newValue : oldI
        storage.setAttributes(makeAttributes(bold: b, italic: it), range: range)
      }
      storage.endEditing()
      let typB =
        trait == .bold ? newValue : ((textView.typingAttributes[.quanBold] as? Bool) ?? style.bold)
      let typI =
        trait == .italic
        ? newValue : ((textView.typingAttributes[.quanItalic] as? Bool) ?? style.italic)
      textView.typingAttributes = makeAttributes(bold: typB, italic: typI)
      textView.setSelectedRange(targetRange)
      layoutManager.invalidateDisplay(forCharacterRange: targetRange)
      textView.needsDisplay = true
      return false
    }

    if totalLen == 0 {
      if trait == .bold { style.bold.toggle() } else { style.italic.toggle() }
      textView.typingAttributes = makeAttributes(bold: style.bold, italic: style.italic)
      return true
    }

    let typB = (textView.typingAttributes[.quanBold] as? Bool) ?? style.bold
    let typI = (textView.typingAttributes[.quanItalic] as? Bool) ?? style.italic
    let nextB = trait == .bold ? !typB : typB
    let nextI = trait == .italic ? !typI : typI
    textView.typingAttributes = makeAttributes(bold: nextB, italic: nextI)
    return false
  }

  func extractRuns() -> (runs: [TextStyleRun]?, uniformBold: Bool, uniformItalic: Bool) {
    guard let storage = textView.textStorage, storage.length > 0 else {
      return (nil, style.bold, style.italic)
    }
    var rawRuns = [TextStyleRun]()
    let fullRange = NSRange(location: 0, length: storage.length)
    storage.enumerateAttributes(in: fullRange, options: []) { attrs, range, _ in
      let b = (attrs[.quanBold] as? Bool) ?? style.bold
      let it = (attrs[.quanItalic] as? Bool) ?? style.italic
      rawRuns.append(
        TextStyleRun(location: range.location, length: range.length, bold: b, italic: it))
    }
    let normalized = TextStyleRun.normalized(
      rawRuns, length: storage.length, defaultBold: style.bold, defaultItalic: style.italic)
    if normalized.count == 1 {
      return (nil, normalized[0].bold, normalized[0].italic)
    }
    return (normalized, style.bold, style.italic)
  }

  func layoutGeometry(anchorTopLeftView: CGPoint) -> CGRect {
    let extracted = extractRuns()
    let measured = TextLayout.textSize(
      of: textView.string, style: style, runs: extracted.runs, scale: effectiveScale)
    measuredTextWidth = measured.width
    let minWidth = max(28, ceil(style.fontSize * effectiveScale * 1.4))
    let boxHeight =
      textView.string.isEmpty
      ? TextLayout.singleLineHeight(for: style, scale: effectiveScale)
      : max(1, ceil(measured.height))
    let boxSize = CGSize(
      width: max(minWidth, ceil(measured.width) + 6),
      height: boxHeight)
    let pad = style.background
      ? TextLayout.backgroundInsets(for: style, scale: effectiveScale)
      : (x: CGFloat(0), y: CGFloat(0), radius: CGFloat(0))
    let insetX = borderMargin + pad.x
    let insetY = borderMargin + pad.y
    let overlayFrame = CGRect(
      x: anchorTopLeftView.x - insetX,
      y: anchorTopLeftView.y - boxSize.height - insetY,
      width: boxSize.width + insetX * 2,
      height: boxSize.height + insetY * 2
    )
    frame = overlayFrame
    textView.frame = CGRect(x: insetX, y: insetY, width: boxSize.width, height: boxSize.height)
    window?.invalidateCursorRects(for: self)
    needsDisplay = true
    return overlayFrame
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .openHand)
    addCursorRect(textView.frame, cursor: .iBeam)
  }

  override func draw(_ dirtyRect: NSRect) {
    let pad = style.background
      ? TextLayout.backgroundInsets(for: style, scale: effectiveScale)
      : (x: CGFloat(0), y: CGFloat(0), radius: CGFloat(0))
    let contentRect = bounds.insetBy(dx: borderMargin, dy: borderMargin)

    if style.background {
      let pillWidth =
        textView.string.isEmpty ? contentRect.width : measuredTextWidth + pad.x * 2
      let pillRect = CGRect(
        x: contentRect.minX, y: contentRect.minY, width: pillWidth, height: contentRect.height)
      let c = NSGraphicsContext.current?.cgContext
      c?.saveGState()
      if style.textShadow {
        c?.setShadow(
          offset: CGSize(width: 0, height: -2 * effectiveScale),
          blur: 6 * effectiveScale,
          color: NSColor.black.withAlphaComponent(0.28 * style.opacity).cgColor)
      }
      NSColor(rgb: style.backgroundRGB).withAlphaComponent(style.opacity).setFill()
      NSBezierPath(roundedRect: pillRect, xRadius: pad.radius, yRadius: pad.radius).fill()
      c?.restoreGState()
    }

    let frameRect = contentRect.insetBy(dx: -3, dy: -3)
    let halo = NSBezierPath(roundedRect: frameRect, xRadius: 4, yRadius: 4)
    halo.lineWidth = 2.0
    NSColor.black.withAlphaComponent(0.32).setStroke()
    halo.stroke()

    let dash = NSBezierPath(roundedRect: frameRect, xRadius: 4, yRadius: 4)
    dash.lineWidth = 1.25
    dash.setLineDash([4, 3], count: 2, phase: 0)
    NSColor.white.withAlphaComponent(0.95).setStroke()
    dash.stroke()
  }

  override func mouseDown(with event: NSEvent) {
    let local = convert(event.locationInWindow, from: nil)
    if textView.frame.contains(local) {
      window?.makeFirstResponder(textView)
      textView.mouseDown(with: event)
      return
    }
    draggingBorder = true
    lastDragPoint = event.locationInWindow
    NSCursor.closedHand.push()
  }

  override func mouseDragged(with event: NSEvent) {
    guard draggingBorder else {
      super.mouseDragged(with: event)
      return
    }
    let current = event.locationInWindow
    let delta = CGPoint(x: current.x - lastDragPoint.x, y: current.y - lastDragPoint.y)
    lastDragPoint = current
    onDragMove?(delta)
  }

  override func mouseUp(with event: NSEvent) {
    if draggingBorder {
      draggingBorder = false
      NSCursor.pop()
      window?.makeFirstResponder(textView)
      return
    }
    super.mouseUp(with: event)
  }
}

struct InlineTextSession {
  var editingID: UUID?
  var originalMark: Annotation?
  var anchorTopLeft: CGPoint
  var angle: CGFloat
  var style: AnnotationStyle
  let overlay: InlineTextOverlayView
}

extension Editor {
  func beginInlineText(at imagePoint: CGPoint) {
    if inlineText != nil { commitInlineText() }
    session.selected = []
    session.lastCommittedID = nil
    let currentStyle = palette.load(.text)
    let docScale = session.document.scale
    let lineH = TextLayout.singleLineHeight(for: currentStyle, scale: docScale)
    let leftX = max(0, min(full.width - 20 * docScale, imagePoint.x))
    let topY = max(lineH, min(full.height, imagePoint.y + lineH / 2))
    startInlineSession(
      editingID: nil,
      originalMark: nil,
      text: "",
      runs: nil,
      anchorTopLeft: CGPoint(x: leftX, y: topY),
      angle: 0,
      style: currentStyle
    )
  }

  func beginInlineText(editing mark: Annotation) {
    guard mark.tool == .text else { return }
    if inlineText != nil { commitInlineText() }
    session.selected = []
    session.lastCommittedID = nil
    let docScale = session.document.scale
    let rect = TextLayout.textRect(
      origin: mark.first, text: mark.text, style: mark.style, runs: mark.textRuns, scale: docScale)
    session.hiddenID = mark.id
    startInlineSession(
      editingID: mark.id,
      originalMark: mark,
      text: mark.text,
      runs: mark.textRuns,
      anchorTopLeft: CGPoint(x: rect.minX, y: rect.maxY),
      angle: mark.angle,
      style: mark.style
    )
    needsDisplay = true
  }

  private func startInlineSession(
    editingID: UUID?,
    originalMark: Annotation?,
    text: String,
    runs: [TextStyleRun]?,
    anchorTopLeft: CGPoint,
    angle: CGFloat,
    style: AnnotationStyle
  ) {
    let overlay = InlineTextOverlayView(frame: .zero)
    let effectiveScale = session.document.scale / max(0.05, scale)
    overlay.setInitialContent(
      text: text, style: style, runs: runs, effectiveScale: effectiveScale)

    overlay.onTextChange = { [weak self] in
      self?.layoutInlineTextOverlay()
    }
    overlay.onSelectionChange = { [weak self] in
      self?.needsDisplay = true
    }
    overlay.onCommit = { [weak self] in
      self?.commitInlineText()
    }
    overlay.onEscape = { [weak self] in
      self?.commitInlineText()
    }
    overlay.onToggleBold = { [weak self] in
      self?.toggleTextTrait(.bold)
    }
    overlay.onToggleItalic = { [weak self] in
      self?.toggleTextTrait(.italic)
    }
    overlay.onStepFontSize = { [weak self] delta in
      self?.adjustStyle(.fontSize, steps: delta, showHUD: false)
    }
    overlay.onDragMove = { [weak self] deltaView in
      self?.moveInlineText(byViewDelta: deltaView)
    }

    inlineText = InlineTextSession(
      editingID: editingID,
      originalMark: originalMark,
      anchorTopLeft: anchorTopLeft,
      angle: angle,
      style: style,
      overlay: overlay
    )
    addSubview(overlay)
    syncInlineTextOverlay()
    if let window {
      if window.isVisible { NSApp.activate(ignoringOtherApps: true) }
      window.makeKeyAndOrderFront(nil)
      window.makeFirstResponder(overlay.textView)
    }
    needsDisplay = true
  }

  func toggleTextTrait(_ trait: TextTrait) {
    if let active = inlineText {
      let updateDefault = active.overlay.toggleTrait(trait)
      if updateDefault {
        if trait == .bold { inlineText?.style.bold.toggle() } else { inlineText?.style.italic.toggle() }
        if let updatedStyle = inlineText?.style {
          palette.save(updatedStyle, for: .text)
        }
      }
      syncInlineTextOverlay()
      needsDisplay = true
      if let window { window.makeFirstResponder(active.overlay.textView) }
      return
    }

    let targetIDs: Set<UUID> =
      !session.selected.isEmpty ? session.selected : (activeEditableMark.map { [$0.id] } ?? [])
    let indices = marks.indices.filter {
      targetIDs.contains(marks[$0].id) && marks[$0].tool == .text
    }
    if !indices.isEmpty {
      let nextValue = !(trait == .bold ? style.bold : style.italic)
      session.checkpoint()
      for idx in indices {
        if trait == .bold {
          marks[idx].style.bold = nextValue
        } else {
          marks[idx].style.italic = nextValue
        }
        if let existingRuns = marks[idx].textRuns, !existingRuns.isEmpty {
          let updatedRuns = existingRuns.map { run in
            var copy = run
            if trait == .bold { copy.bold = nextValue } else { copy.italic = nextValue }
            return copy
          }
          let len = (marks[idx].text as NSString).length
          let normalized = TextStyleRun.normalized(
            updatedRuns, length: len, defaultBold: marks[idx].style.bold,
            defaultItalic: marks[idx].style.italic)
          if normalized.count <= 1 {
            marks[idx].textRuns = nil
            if let only = normalized.first {
              marks[idx].style.bold = only.bold
              marks[idx].style.italic = only.italic
            }
          } else {
            marks[idx].textRuns = normalized
          }
        }
      }
      var saved = palette.load(.text)
      if trait == .bold { saved.bold = nextValue } else { saved.italic = nextValue }
      palette.save(saved, for: .text)
      needsDisplay = true
      return
    }

    updateStyle {
      if trait == .bold { $0.bold.toggle() } else { $0.italic.toggle() }
    }
  }

  func moveInlineText(byViewDelta delta: CGPoint) {
    guard var active = inlineText else { return }
    active.anchorTopLeft.x += delta.x * scale
    active.anchorTopLeft.y += delta.y * scale
    inlineText = active
    layoutInlineTextOverlay()
  }

  func layoutInlineTextOverlay() {
    guard let active = inlineText else { return }
    let anchorView = CGPoint(
      x: active.anchorTopLeft.x / scale + offset.x,
      y: active.anchorTopLeft.y / scale + offset.y)
    let overlayFrame = active.overlay.layoutGeometry(anchorTopLeftView: anchorView)
    if let canvas {
      active.overlay.isHidden = !canvas.viewport.intersects(overlayFrame)
    } else {
      active.overlay.isHidden = false
    }
  }

  func syncInlineTextOverlay() {
    guard let active = inlineText else { return }
    let effectiveScale = session.document.scale / max(0.05, scale)
    active.overlay.apply(style: active.style, effectiveScale: effectiveScale)
    layoutInlineTextOverlay()
  }

  func commitInlineText() {
    guard let active = inlineText else { return }
    closeColorPicker()
    let rawText = active.overlay.currentText
    let isEmpty = rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    let extracted = active.overlay.extractRuns()
    var committedStyle = active.style
    if extracted.runs == nil {
      committedStyle.bold = extracted.uniformBold
      committedStyle.italic = extracted.uniformItalic
    }
    let docScale = session.document.scale
    let size = TextLayout.textSize(
      of: rawText, style: committedStyle, runs: extracted.runs, scale: docScale)
    let originBottomLeft = CGPoint(
      x: active.anchorTopLeft.x, y: active.anchorTopLeft.y - size.height)

    active.overlay.removeFromSuperview()
    inlineText = nil
    session.hiddenID = nil

    if let editingID = active.editingID,
      let idx = marks.firstIndex(where: { $0.id == editingID })
    {
      if isEmpty {
        session.checkpoint()
        marks.remove(at: idx)
        if session.lastCommittedID == editingID { session.lastCommittedID = nil }
      } else {
        var updated = marks[idx]
        updated.points = [originBottomLeft]
        updated.angle = active.angle
        updated.text = rawText
        updated.style = committedStyle
        updated.textRuns = extracted.runs
        if updated != marks[idx] {
          session.checkpoint()
          marks[idx] = updated
        }
        session.lastCommittedID = editingID
      }
    } else if !isEmpty {
      session.draft = Annotation(
        tool: .text,
        points: [originBottomLeft],
        angle: active.angle,
        text: rawText,
        style: committedStyle,
        textRuns: extracted.runs)
      session.commit()
    }

    if let window, window.firstResponder === active.overlay.textView {
      window.makeFirstResponder(self)
    }
    needsDisplay = true
  }

  func cancelInlineText() {
    guard let active = inlineText else { return }
    closeColorPicker()
    active.overlay.removeFromSuperview()
    inlineText = nil
    session.hiddenID = nil
    if let window, window.firstResponder === active.overlay.textView {
      window.makeFirstResponder(self)
    }
    needsDisplay = true
  }
}

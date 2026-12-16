import AppKit
import SwiftUI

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
        TextField(tr("text.search_fonts"), text: $query)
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
              displayName: tr("text.system"),
              subtitle: nil
            )

            if !recentEntries.isEmpty {
              sectionHeader(tr("style.recent"))
              ForEach(recentEntries) { entry in
                fontRow(
                  family: entry.family,
                  displayName: entry.displayName,
                  subtitle: entry.displayName != entry.family ? entry.family : nil
                )
              }
            }

            sectionHeader(tr("text.all_system_fonts"))
          }

          if filteredFamilies.isEmpty {
            Text(tr("text.no_matching_fonts"))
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
      case .background: return tr("text.background_color")
      case .outline: return tr("text.outline_color")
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
              Text(tr("text.back"))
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
            Text(tr("style.background"))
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
            Text(tr("style.outline"))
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
          Text(tr("style.soft_shadow"))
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
      .help(tr("text.custom_color"))
    }
  }
}


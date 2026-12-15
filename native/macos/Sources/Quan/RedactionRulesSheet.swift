import AppKit
import SwiftUI

struct RedactionRulesDraft: Equatable {
  var selection: Set<SensitiveCategory>

  init(selection: Set<SensitiveCategory>) {
    self.selection = selection
  }

  init(prefs: UserDefaults = defaults) {
    self.selection = SensitiveCategory.enabled(prefs)
  }

  var enabledCount: Int { selection.count }
  var totalCount: Int { SensitiveCategory.allCases.count }
  var isAllSelected: Bool { selection.count == totalCount }

  var counterLabel: String {
    tr(
      "已启用 \(enabledCount) / \(totalCount) 项",
      "已啟用 \(enabledCount) / \(totalCount) 項",
      "\(enabledCount) / \(totalCount) enabled"
    )
  }

  var toggleAllLabel: String {
    isAllSelected
      ? tr("清空", "清空", "Clear")
      : tr("全选", "全選", "Select All")
  }

  func contains(_ category: SensitiveCategory) -> Bool {
    selection.contains(category)
  }

  mutating func toggle(_ category: SensitiveCategory) {
    if selection.contains(category) {
      selection.remove(category)
    } else {
      selection.insert(category)
    }
  }

  mutating func toggleSelectAll() {
    if isAllSelected {
      selection.removeAll()
    } else {
      selection = Set(SensitiveCategory.allCases)
    }
  }

  mutating func resetToDefaults() {
    selection = SensitiveCategory.defaultEnabledSet
  }

  func commit(to prefs: UserDefaults = defaults) {
    SensitiveCategory.save(selection, to: prefs)
  }
}

struct RedactionRulesSheet: View {
  static let width: CGFloat = 520

  let prefs: UserDefaults
  var onCommit: ((Set<SensitiveCategory>) -> Void)?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.colorScheme) private var colorScheme
  @State private var draft: RedactionRulesDraft

  init(
    prefs: UserDefaults = defaults,
    initialSelection: Set<SensitiveCategory>? = nil,
    onCommit: ((Set<SensitiveCategory>) -> Void)? = nil
  ) {
    self.prefs = prefs
    self.onCommit = onCommit
    let resolved = initialSelection ?? SensitiveCategory.enabled(prefs)
    _draft = State(initialValue: RedactionRulesDraft(selection: resolved))
  }

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      bodyContent
      Divider()
      footer
    }
    .frame(width: Self.width)
    .fixedSize(horizontal: false, vertical: true)
    .background(Color(nsColor: .windowBackgroundColor))
  }

  private var header: some View {
    HStack(alignment: .top, spacing: 12) {
      VStack(alignment: .leading, spacing: 3) {
        Text(tr("一键遮挡规则", "一鍵遮蔽規則", "Auto-Redaction Rules"))
          .font(.system(size: 15.5, weight: .bold))
          .foregroundStyle(.primary)
        Text(
          tr(
            "识别完全在本机离线完成，可能存在漏报，分享前请核对画面。",
            "辨識完全在本機離線完成，可能會有遺漏，分享前請核對畫面。",
            "Detection runs offline on this Mac and may miss items. Review before sharing."
          )
        )
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 8)
      QuietCapsuleButton(title: tr("恢复默认", "恢復預設", "Reset Defaults")) {
        draft.resetToDefaults()
      }
      .fixedSize()
      .padding(.top, 1)
    }
    .padding(.horizontal, 18)
    .padding(.top, 16)
    .padding(.bottom, 13)
  }

  private var bodyContent: some View {
    VStack(alignment: .leading, spacing: 14) {
      ForEach(SensitiveGroup.allCases) { group in
        VStack(alignment: .leading, spacing: 6) {
          Text(group.title)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
          RedactionRuleGroupCard(
            categories: group.categories,
            selection: draft.selection,
            toggle: { draft.toggle($0) }
          )
        }
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 14)
  }

  private var footer: some View {
    HStack(spacing: 10) {
      HStack(spacing: 10) {
        Text(draft.counterLabel)
          .font(.system(size: 12))
          .monospacedDigit()
          .foregroundStyle(.secondary)
        Button {
          draft.toggleSelectAll()
        } label: {
          Text(draft.toggleAllLabel)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)
      }
      Spacer()
      SecondaryBorderedButton(title: tr("取消", "取消", "Cancel")) {
        dismiss()
      }
      .keyboardShortcut(.cancelAction)
      PrimaryAccentButton(title: tr("完成", "完成", "Done")) {
        draft.commit(to: prefs)
        onCommit?(draft.selection)
        dismiss()
      }
      .keyboardShortcut(.defaultAction)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
  }
}

private struct RedactionRuleGroupCard: View {
  let categories: [SensitiveCategory]
  let selection: Set<SensitiveCategory>
  let toggle: (SensitiveCategory) -> Void
  @Environment(\.colorScheme) private var colorScheme

  private var hairlineColor: Color {
    Color(nsColor: .separatorColor).opacity(colorScheme == .dark ? 0.65 : 0.75)
  }

  private var rows: [(SensitiveCategory, SensitiveCategory?)] {
    stride(from: 0, to: categories.count, by: 2).map { index in
      let right = index + 1 < categories.count ? categories[index + 1] : nil
      return (categories[index], right)
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, pair in
        if rowIndex > 0 {
          Rectangle()
            .fill(hairlineColor)
            .frame(height: 1)
            .padding(.horizontal, 10)
        }
        HStack(spacing: 0) {
          RedactionRuleCell(
            category: pair.0,
            checked: selection.contains(pair.0),
            action: { toggle(pair.0) }
          )
          .frame(maxWidth: .infinity, alignment: .leading)

          Rectangle()
            .fill(hairlineColor)
            .frame(width: 1)
            .padding(.vertical, 8)

          if let right = pair.1 {
            RedactionRuleCell(
              category: right,
              checked: selection.contains(right),
              action: { toggle(right) }
            )
            .frame(maxWidth: .infinity, alignment: .leading)
          } else {
            Color.clear
              .frame(maxWidth: .infinity)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
      }
    }
    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
    .clipShape(RoundedRectangle(cornerRadius: 12))
    .overlay(
      RoundedRectangle(cornerRadius: 12)
        .strokeBorder(Color(nsColor: .separatorColor))
    )
  }
}

private struct RedactionRuleCell: View {
  let category: SensitiveCategory
  let checked: Bool
  let action: () -> Void
  @Environment(\.colorScheme) private var colorScheme
  @State private var hovered = false

  private var hoverFill: Color {
    guard hovered else { return .clear }
    return colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.035)
  }

  private var uncheckedBorder: Color {
    colorScheme == .dark ? Color.white.opacity(0.30) : Color.black.opacity(0.24)
  }

  var body: some View {
    Button(action: action) {
      HStack(alignment: .top, spacing: 8) {
        ZStack {
          if checked {
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
              .fill(Color.accentColor)
            Image(systemName: "checkmark")
              .font(.system(size: 10, weight: .bold))
              .foregroundStyle(.white)
          } else {
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
              .strokeBorder(uncheckedBorder, lineWidth: 1.25)
          }
        }
        .frame(width: 16, height: 16)
        .padding(.top, 1.5)

        VStack(alignment: .leading, spacing: 2) {
          Text(category.title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .truncationMode(.tail)
          Text(category.subtitle)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.92)
            .truncationMode(.tail)
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 11)
      .padding(.vertical, 10)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(hoverFill)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(category.title)
    .accessibilityValue(
      checked ? tr("已启用", "已啟用", "Enabled") : tr("未启用", "未啟用", "Disabled")
    )
    .accessibilityAddTraits(checked ? [.isButton, .isSelected] : .isButton)
  }
}

private struct PrimaryAccentButton: View {
  let title: String
  let action: () -> Void
  @State private var hovered = false

  var body: some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(.white)
        .padding(.vertical, 5)
        .padding(.horizontal, 14)
        .background(
          Color.accentColor.opacity(hovered ? 0.88 : 1),
          in: RoundedRectangle(cornerRadius: 7)
        )
        .contentShape(RoundedRectangle(cornerRadius: 7))
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
  }
}

private struct QuietCapsuleButton: View {
  let title: String
  let action: () -> Void
  @Environment(\.colorScheme) private var colorScheme
  @State private var hovered = false

  private var fill: Color {
    if colorScheme == .dark {
      return Color.white.opacity(hovered ? 0.16 : 0.10)
    }
    return Color.black.opacity(hovered ? 0.11 : 0.06)
  }

  var body: some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.primary)
        .padding(.vertical, 5)
        .padding(.horizontal, 11)
        .background(fill, in: Capsule())
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
  }
}

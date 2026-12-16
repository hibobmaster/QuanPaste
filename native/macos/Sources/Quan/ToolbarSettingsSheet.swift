import AppKit
import SwiftUI

struct ToolbarSettingsDraft: Equatable {
  var config: ToolbarConfig

  init(config: ToolbarConfig) {
    self.config = config.normalized()
  }

  init(prefs: UserDefaults = defaults) {
    self.config = ToolbarConfig.load(from: prefs)
  }

  var pinnedCount: Int { config.pinned.count }
  var totalCount: Int { CaptureTool.all.count }
  var isAllPinned: Bool { pinnedCount == totalCount }

  var counterLabel: String {
    tr(
      "主栏显示 \(pinnedCount) / \(totalCount) 项",
      "主列顯示 \(pinnedCount) / \(totalCount) 項",
      "\(pinnedCount) / \(totalCount) pinned"
    )
  }

  func isPinned(_ id: String) -> Bool {
    config.isPinned(id)
  }

  mutating func toggle(_ id: String) {
    config.setPinned(id, !config.isPinned(id))
  }

  mutating func moveUp(_ id: String, in group: ToolbarGroup) {
    config.move(id, in: group, by: -1)
  }

  mutating func moveDown(_ id: String, in group: ToolbarGroup) {
    config.move(id, in: group, by: 1)
  }

  mutating func move(_ id: String, before targetID: String, in group: ToolbarGroup) {
    config.move(id, before: targetID, in: group)
  }

  mutating func resetToDefaults() {
    config = .default
  }

  mutating func showAll() {
    config.pinned = Set(CaptureTool.all.map(\.id))
    config = config.normalized()
  }

  func commit(to prefs: UserDefaults = defaults) {
    config.save(to: prefs)
  }
}

struct ToolbarSettingsSheet: View {
  static let width: CGFloat = 520

  let prefs: UserDefaults
  var onCommit: ((ToolbarConfig) -> Void)?
  var onDismiss: (() -> Void)?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.colorScheme) private var colorScheme
  @State private var draft: ToolbarSettingsDraft
  @State private var draggingID: String?

  init(
    prefs: UserDefaults = defaults,
    initialConfig: ToolbarConfig? = nil,
    onCommit: ((ToolbarConfig) -> Void)? = nil,
    onDismiss: (() -> Void)? = nil
  ) {
    self.prefs = prefs
    self.onCommit = onCommit
    self.onDismiss = onDismiss
    let resolved = (initialConfig ?? ToolbarConfig.load(from: prefs)).normalized()
    _draft = State(initialValue: ToolbarSettingsDraft(config: resolved))
  }

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      previewSection
      Divider()
      groupListSection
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
        Text(tr("自定义截图工具栏", "自訂截圖工具列", "Customize Capture Toolbar"))
          .font(.system(size: 15.5, weight: .bold))
          .foregroundStyle(.primary)
        Text(
          tr(
            "选择常驻主栏的工具，其余自动收进「•••」菜单；所有快捷键始终可用。",
            "選擇常駐主列的工具，其餘自動收進「•••」選單；所有快速鍵始終可用。",
            "Choose tools pinned to the main bar. Others move to \"•••\", while shortcuts stay active."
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
    .padding(.top, 15)
    .padding(.bottom, 12)
  }

  private var previewSection: some View {
    let previewSections = previewGroups
    return VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(tr("主栏实时预览", "主列即時預覽", "Live Toolbar Preview"))
          .font(.system(size: 11.5, weight: .medium))
          .foregroundStyle(.secondary)
        Spacer()
        Text(
          draft.isAllPinned
            ? tr("全部常驻 · 无折叠", "全部常駐 · 無摺疊", "All pinned")
            : tr(
              "已折叠 \(draft.totalCount - draft.pinnedCount) 项至 •••",
              "已摺疊 \(draft.totalCount - draft.pinnedCount) 項至 •••",
              "\(draft.totalCount - draft.pinnedCount) folded into •••"
            )
        )
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
      }

      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 0) {
          ForEach(Array(previewSections.enumerated()), id: \.offset) { idx, section in
            if idx > 0 {
              Rectangle()
                .fill(Color.white.opacity(0.20))
                .frame(width: 1, height: 18)
                .padding(.horizontal, 4)
            }
            if section.isEmpty {
              Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
                .frame(width: 24, height: 28)
            } else {
              HStack(spacing: 1) {
                ForEach(section, id: \.id) { tool in
                  Image(systemName: tool.icon)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 28)
                    .help(tool.hint)
                }
              }
            }
          }
        }
        .padding(.horizontal, 6)
        .frame(height: 34)
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
          RoundedRectangle(cornerRadius: 8)
            .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.14 : 0.08), lineWidth: 0.5)
        )
      }
      .frame(height: 36)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 10)
  }

  private var previewGroups: [[CaptureTool]] {
    let left = [ToolbarGroup.annotate, .capture, .edit].map { group in
      draft.config.pinnedIndices(in: group).map { CaptureTool.all[$0] }
    }.filter { !$0.isEmpty }
    let output = draft.config.pinnedIndices(in: .output).map { CaptureTool.all[$0] }
    var sections = left
    if !draft.isAllPinned {
      sections.append([])  // Represents the ••• overflow slot before Output.
    }
    if !output.isEmpty {
      sections.append(output)
    }
    return sections
  }

  private var groupListSection: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        ForEach(ToolbarGroup.allCases) { group in
          let tools = draft.config.orderedTools(in: group)
          let groupPinned = tools.filter { draft.isPinned($0.id) }.count
          VStack(alignment: .leading, spacing: 5) {
            HStack {
              Text(group.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
              Spacer()
              Text("\(groupPinned) / \(tools.count)")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
              ForEach(Array(tools.enumerated()), id: \.element.id) { idx, tool in
                if idx > 0 {
                  Divider().padding(.horizontal, 10)
                }
                ToolbarToolRow(
                  tool: tool,
                  group: group,
                  pinned: draft.isPinned(tool.id),
                  canMoveUp: draft.config.canMove(tool.id, in: group, by: -1),
                  canMoveDown: draft.config.canMove(tool.id, in: group, by: 1),
                  isDragging: draggingID == tool.id,
                  onToggle: { draft.toggle(tool.id) },
                  onMoveUp: { draft.moveUp(tool.id, in: group) },
                  onMoveDown: { draft.moveDown(tool.id, in: group) }
                )
                .modifier(
                  ToolbarRowReorderModifier(
                    tool: tool,
                    group: group,
                    draggingID: $draggingID,
                    onReorder: { sourceID, targetID in
                      draft.move(sourceID, before: targetID, in: group)
                    }
                  )
                )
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
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 12)
    }
    .frame(height: 295)
  }

  private var footer: some View {
    HStack(spacing: 10) {
      HStack(spacing: 10) {
        Text(draft.counterLabel)
          .font(.system(size: 12))
          .monospacedDigit()
          .foregroundStyle(.secondary)
        if !draft.isAllPinned {
          Button {
            draft.showAll()
          } label: {
            Text(tr("全部显示", "全部顯示", "Show All"))
              .font(.system(size: 12, weight: .medium))
              .foregroundStyle(Color.accentColor)
          }
          .buttonStyle(.plain)
        }
      }
      Spacer()
      SecondaryBorderedButton(title: tr("取消", "取消", "Cancel")) {
        if let onDismiss { onDismiss() } else { dismiss() }
      }
      .keyboardShortcut(.cancelAction)
      PrimaryAccentButton(title: tr("完成", "完成", "Done")) {
        draft.commit(to: prefs)
        onCommit?(draft.config)
        if let onDismiss { onDismiss() } else { dismiss() }
      }
      .keyboardShortcut(.defaultAction)
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 12)
  }
}

private struct ToolbarRowReorderModifier: ViewModifier {
  let tool: CaptureTool
  let group: ToolbarGroup
  @Binding var draggingID: String?
  let onReorder: (String, String) -> Void

  func body(content: Content) -> some View {
    if tool.isLocked {
      content
    } else {
      content
        .draggable(tool.id) {
          HStack(spacing: 6) {
            Image(systemName: tool.icon)
            Text(tool.title)
          }
          .font(.system(size: 12, weight: .medium))
          .padding(.horizontal, 10)
          .padding(.vertical, 6)
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
          .onAppear { draggingID = tool.id }
        }
        .dropDestination(for: String.self) { items, _ in
          defer { draggingID = nil }
          guard let sourceID = items.first,
            let sourceIdx = CaptureTool.indexByID[sourceID],
            CaptureTool.all[sourceIdx].group == group,
            !CaptureTool.all[sourceIdx].isLocked
          else { return false }
          onReorder(sourceID, tool.id)
          return true
        } isTargeted: { targeted in
          if !targeted && draggingID == tool.id {
            draggingID = nil
          }
        }
    }
  }
}

private struct ToolbarToolRow: View {
  let tool: CaptureTool
  let group: ToolbarGroup
  let pinned: Bool
  let canMoveUp: Bool
  let canMoveDown: Bool
  let isDragging: Bool
  let onToggle: () -> Void
  let onMoveUp: () -> Void
  let onMoveDown: () -> Void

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
    HStack(spacing: 10) {
      Button(action: onToggle) {
        HStack(spacing: 10) {
          ZStack {
            if tool.isLocked {
              RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .fill(Color.secondary.opacity(0.25))
              Image(systemName: "lock.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
            } else if pinned {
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

          Image(systemName: tool.icon)
            .font(.system(size: 13))
            .foregroundStyle(pinned ? .primary : .secondary)
            .frame(width: 18)

          Text(tool.title)
            .font(.system(size: 13))
            .foregroundStyle(pinned ? .primary : .secondary)
            .lineLimit(1)
            .truncationMode(.tail)

          Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(tool.isLocked)
      .help(
        tool.isLocked
          ? tr("必留操作，始终固定在主栏右侧", "必留操作，始終固定在主列右側", "Always pinned on the main toolbar")
          : tool.hint
      )

      Text(tool.shortcutLabel)
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))

      HStack(spacing: 2) {
        if tool.isLocked {
          Color.clear.frame(width: 38, height: 20)
        } else {
          Button(action: onMoveUp) {
            Image(systemName: "chevron.up")
              .font(.system(size: 10, weight: .semibold))
              .frame(width: 18, height: 20)
          }
          .buttonStyle(.plain)
          .foregroundStyle(canMoveUp ? .primary : .tertiary)
          .disabled(!canMoveUp)
          .accessibilityLabel(tr("上移", "上移", "Move up") + " " + tool.title)

          Button(action: onMoveDown) {
            Image(systemName: "chevron.down")
              .font(.system(size: 10, weight: .semibold))
              .frame(width: 18, height: 20)
          }
          .buttonStyle(.plain)
          .foregroundStyle(canMoveDown ? .primary : .tertiary)
          .disabled(!canMoveDown)
          .accessibilityLabel(tr("下移", "下移", "Move down") + " " + tool.title)
        }
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 7)
    .background(hoverFill)
    .opacity(isDragging ? 0.55 : 1)
    .onHover { hovered = $0 }
  }
}

@MainActor final class ToolbarCustomizerPanel: NSObject, NSWindowDelegate {
  static let shared = ToolbarCustomizerPanel()
  private var window: NSPanel?
  private weak var hostWindow: NSWindow?

  func show(
    prefs: UserDefaults = defaults, hostWindow: NSWindow? = nil, onCommit: (() -> Void)? = nil
  ) {
    close()
    self.hostWindow = hostWindow
    let panel = NSPanel(
      contentRect: CGRect(x: 0, y: 0, width: ToolbarSettingsSheet.width, height: 500),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.title = tr("自定义截图工具栏", "自訂截圖工具列", "Customize Capture Toolbar")
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
    panel.delegate = self
    panel.hidesOnDeactivate = false
    let sheet = ToolbarSettingsSheet(
      prefs: prefs,
      onCommit: { _ in onCommit?() },
      onDismiss: { [weak self] in self?.close() }
    ).defaultAppStorage(prefs)
    let host = NSHostingView(rootView: sheet)
    let ideal = host.intrinsicContentSize
    host.sizingOptions = []
    panel.contentView = host
    panel.setContentSize(NSSize(width: ToolbarSettingsSheet.width, height: ideal.height))
    panel.center()
    panel.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    window = panel
  }

  func close() {
    window?.close()
  }

  func windowWillClose(_ notification: Notification) {
    let restoreTarget = hostWindow
    window?.contentView = nil
    window = nil
    hostWindow = nil
    if let restoreTarget, restoreTarget.isVisible {
      restoreTarget.makeKeyAndOrderFront(nil)
    } else if let panel = app.panels.first(where: { $0.isVisible }) {
      panel.makeKeyAndOrderFront(nil)
    }
  }
}

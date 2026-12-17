import AppKit
import SwiftUI

struct ScrollControls: View {
  @ObservedObject var model: ScrollController

  private var statusColor: Color {
    if model.paused || model.warning { return .orange }
    return model.automatic ? .blue : .green
  }

  private var statusTitle: String {
    if model.paused { return tr("scroll.paused") }
    if model.warning { return tr("scroll.scroll_back") }
    return model.automatic
      ? tr("scroll.auto_scrolling") : tr("scroll.manual_scroll")
  }

  var body: some View {
    VStack(spacing: 10) {
      // Header: live status dot + clear mode state + collapse button
      HStack(alignment: .center, spacing: 8) {
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 6) {
            Circle()
              .fill(statusColor)
              .frame(width: 8, height: 8)
              .shadow(color: statusColor.opacity(0.5), radius: 3)
            Text(statusTitle)
              .font(.system(size: 13, weight: .semibold))
              .lineLimit(1)
          }
          Text(model.info.isEmpty ? tr("scroll.preparing") : model.info)
            .font(.system(size: 10.5).monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        Spacer(minLength: 4)
        Button {
          model.toggleCollapsed()
        } label: {
          Image(systemName: model.collapsed ? "chevron.down" : "chevron.up")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 22, height: 22)
            .background(Color.primary.opacity(0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .help(
          model.collapsed
            ? tr("scroll.show_preview") : tr("scroll.hide_preview"))
      }

      // Collapsible live tail preview with height ratio badge
      if !model.collapsed {
        ZStack(alignment: .bottomTrailing) {
          RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color.primary.opacity(0.05))
          if let preview = model.preview {
            Image(nsImage: preview)
              .resizable()
              .scaledToFit()
              .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
              .padding(3)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          } else {
            VStack(spacing: 6) {
              ProgressView().controlSize(.small)
              Text(tr("scroll.capturing"))
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
          }
          if let ratio = model.heightRatioLabel {
            Text(ratio)
              .font(.system(size: 10, weight: .semibold).monospacedDigit())
              .foregroundStyle(.white)
              .padding(.horizontal, 6)
              .padding(.vertical, 2)
              .background(.black.opacity(0.62), in: Capsule())
              .padding(6)
          }
        }
        .frame(height: 172)
        .overlay(
          RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(
            (model.warning || model.paused)
              ? Color.orange.opacity(0.55) : Color.primary.opacity(0.1),
            lineWidth: 0.75)
        )
      }

      // Contextual status hint
      Text(model.hint)
        .font(.system(size: 11))
        .foregroundStyle((model.warning || model.paused) ? .orange : .secondary)
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .frame(maxWidth: .infinity, minHeight: 28)

      // Mode switcher ([ Auto | Manual ]) + Pause/Resume + Undo
      HStack(spacing: 6) {
        HStack(spacing: 2) {
          modePill(tr("scroll.auto"), active: model.automatic) {
            model.setAutomatic(true)
          }
          modePill(tr("scroll.manual"), active: !model.automatic) {
            model.setAutomatic(false)
          }
        }
        .padding(2)
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

        Spacer(minLength: 2)

        iconActionButton(
          systemName: model.paused ? "play.fill" : "pause.fill",
          help: model.paused
            ? (model.shortcutsActive ? tr("scroll.resume_space") : tr("scroll.resume"))
            : (model.shortcutsActive ? tr("scroll.pause_space") : tr("scroll.pause"))
        ) {
          model.togglePause()
        }

        Button {
          model.undo()
        } label: {
          HStack(spacing: 2) {
            Image(systemName: "arrow.uturn.backward")
              .font(.system(size: 11, weight: .medium))
            if model.undoCount > 1 {
              Text("\(model.undoCount)").font(.system(size: 10, weight: .medium).monospacedDigit())
            }
          }
          .frame(minWidth: 26, minHeight: 24)
          .padding(.horizontal, model.undoCount > 1 ? 5 : 0)
          .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .opacity(model.canUndo ? 1 : 0.38)
        .disabled(!model.canUndo)
        .help(model.shortcutsActive ? tr("scroll.undo_last_frame_z") : tr("scroll.undo_last_frame"))
      }

      Divider().opacity(0.5)

      // Primary actions: Cancel, Quick Copy, Finish
      HStack(spacing: 6) {
        Button(tr("recipe.cancel")) {
          model.close()
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .help(model.shortcutsActive ? tr("scroll.cancel_esc") : tr("recipe.cancel"))

        Button {
          model.finish(quickCopy: true)
        } label: {
          Image(systemName: "doc.on.doc")
            .font(.system(size: 12, weight: .medium))
            .frame(width: 20, height: 16)
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .disabled(!model.ready)
        .help(tr("scroll.copy_directly_to_clipboard"))

        Button {
          model.finish()
        } label: {
          Text(tr("advanced.done"))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.regular)
        .disabled(!model.ready)
        .help(
          model.shortcutsActive ? tr("scroll.finish_and_edit_return") : tr("scroll.finish_and_edit")
        )
      }

      Text(
        model.shortcutsActive ? tr("scroll.space_pause_done_esc") : tr("scroll.use_controls_above")
      )
      .font(.system(size: 10))
      .foregroundStyle(.tertiary)
      .lineLimit(1)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 11)
    .frame(
      width: ScrollController.panelWidth,
      height: model.collapsed ? ScrollController.collapsedHeight : ScrollController.expandedHeight,
      alignment: .top
    )
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(
        (model.warning || model.paused)
          ? Color.orange.opacity(0.45) : Color.primary.opacity(0.14),
        lineWidth: 0.75)
    )
  }

  private func modePill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 11, weight: active ? .semibold : .regular))
        .foregroundStyle(active ? Color.primary : Color.secondary)
        .padding(.horizontal, 10)
        .frame(height: 20)
        .background(
          active ? Color(nsColor: .controlBackgroundColor) : Color.clear,
          in: RoundedRectangle(cornerRadius: 5, style: .continuous)
        )
        .shadow(color: active ? .black.opacity(0.12) : .clear, radius: 1, y: 0.5)
    }
    .buttonStyle(.plain)
  }

  private func iconActionButton(
    systemName: String, help: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.system(size: 11, weight: .medium))
        .frame(width: 26, height: 24)
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
    .buttonStyle(.plain)
    .help(help)
  }
}

package extension Editor {
  func startScroll() {
    guard let id = displayID, let display = NSScreen.screens.first(where: { $0.displayID == id }),
      let rect = selection?.integral.intersection(full), rect.width >= 64, rect.height >= 80
    else {
      alert(
        tr("scroll.select_at_least_64"))
      return
    }
    guard marks.isEmpty, board == .original else {
      alert(tr("scroll.start_scrolling_before_adding"))
      return
    }
    let model = ScrollController(display: display, rect: rect, environment: environment)
    guard model.target != nil else {
      alert(
        tr("scroll.no_target_window_found"))
      return
    }
    // If QuanPaste was activated (e.g. via mouse-clicking the menu bar or overflow menu)
    // or the user selected a background window, cleanly hand activation back to the target
    // window once before starting auto-scroll.
    if PrivacyPane.hasAutoScrollAccess(),
      NSApp.isActive || !model.automatic
    {
      model.shouldActivateTarget = true
    }
    CaptureRegion(display: id, rect: rect, scale: scale).save(environment.preferences)
    // Closing a screen-saver panel can leave its fading surface in the
    // WindowServer hit test even after close() returns.
    let agent = environment.agent
    for overlay in agent.panels {
      overlay.ignoresMouseEvents = true
      overlay.animationBehavior = .none
      overlay.orderOut(nil)
    }
    agent.end(preserveRequest: true)
    agent.busy = true
    agent.scrolling = model
    model.present()
  }
}

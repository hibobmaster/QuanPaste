import AppKit
import SwiftUI

@MainActor func askText(_ title: String, _ value: String = "", hint: String = "") -> String? {
  let dialog = NSAlert()
  let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 310, height: 26))
  field.stringValue = value
  dialog.messageText = title
  dialog.informativeText = hint
  dialog.accessoryView = field
  dialog.window.initialFirstResponder = field
  dialog.addButton(withTitle: tr("style.ok"))
  dialog.addButton(withTitle: tr("recipe.cancel")).keyEquivalent = "\u{1b}"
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


enum StylePopoverKind: Equatable {
  case color, font, effects
}

final class StylePopoverDelegate: NSObject, NSPopoverDelegate {
  var onClose: (() -> Void)?
  func popoverDidClose(_ notification: Notification) {
    onClose?()
  }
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
        .help(tr("style.system_color_panel"))
        .accessibilityLabel(tr("style.system_color_panel"))
      }

      if !recent.isEmpty {
        VStack(alignment: .leading, spacing: 5) {
          Text(tr("style.recent"))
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


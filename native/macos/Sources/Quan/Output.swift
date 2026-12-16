import AppKit
import ScreenCaptureKit
import SwiftUI

enum OutputAction { case copy, copyFile, external, pin, save, quick }
enum BoardMode: CaseIterable {
  case original, white, clear
  var label: String {
    switch self {
    case .original: return tr("原图", "原圖", "Original")
    case .white: return tr("白板", "白板", "Whiteboard")
    case .clear: return tr("透明白板", "透明白板", "Transparent board")
    }
  }
}
struct FrameStyle: Codable, Equatable {
  var radius: Int = 0
  var border: Int = 0
  var shadow = false
  init(_ prefs: UserDefaults = defaults) {
    radius = min(128, max(0, prefs.integer(forKey: "cornerRadius")))
    border = min(32, max(0, prefs.integer(forKey: "border")))
    shadow = prefs.bool(forKey: "shadow")
  }
  static var plain: Self {
    var value = Self()
    value.radius = 0
    value.border = 0
    value.shadow = false
    return value
  }
  var padding: Int { border + (shadow ? 20 : 0) }
  func render(_ img: CGImage) -> CGImage? {
    guard padding > 0 || radius > 0 else { return img }
    guard let c = RenderPipeline.bitmap(img.width + 2 * padding, img.height + 2 * padding) else {
      return nil
    }
    let r = img.pixelBounds.offsetBy(dx: CGFloat(padding), dy: CGFloat(padding))
    let curve = min(CGFloat(radius), r.width / 2, r.height / 2)
    let path = CGPath(roundedRect: r, cornerWidth: curve, cornerHeight: curve, transform: nil)
    c.saveGState()
    if shadow {
      c.setShadow(
        offset: CGSize(width: 0, height: -4), blur: 12,
        color: NSColor.black.withAlphaComponent(0.45).cgColor)
    }
    c.beginTransparencyLayer(auxiliaryInfo: nil)
    if border > 0 {
      c.addPath(path)
      c.setStrokeColor(CGColor.white)
      c.setLineWidth(CGFloat(2 * border))
      c.strokePath()
    }
    c.addPath(path)
    c.clip()
    c.setBlendMode(.copy)
    c.draw(img, in: r)
    c.endTransparencyLayer()
    c.restoreGState()
    return c.makeImage()
  }
}

struct FrameSettings: View {
  @AppStorage("autoExport") var auto = false
  @AppStorage("cornerRadius") var radius = 0
  @AppStorage("border") var border = 0
  @AppStorage("shadow") var shadow = false
  var body: some View {
    SettingsControl(tr("复制或贴图时自动保存", "複製或貼圖時自動儲存", "Auto-save on copy or pin")) {
      Toggle("", isOn: $auto).labelsHidden().toggleStyle(.switch).controlSize(.small)
    }
    Divider()
    SettingsControl(tr("截图外观", "截圖外觀", "Frame")) {
      HStack(spacing: 12) {
        picker(tr("圆角", "圓角", "Radius"), $radius, [0, 4, 8, 12, 16, 24, 32, 48, 64])
        picker(tr("白边", "白邊", "Border"), $border, [0, 1, 2, 4, 8, 12, 16, 24, 32])
        Toggle(tr("阴影", "陰影", "Shadow"), isOn: $shadow)
      }
    }
  }
  func picker(_ title: String, _ value: Binding<Int>, _ choices: [Int]) -> some View {
    HStack(spacing: 6) {
      Text(title).foregroundStyle(.secondary).fixedSize()
      Picker(title, selection: value) {
        ForEach(choices, id: \.self) { Text("\($0) px").tag($0) }
      }.labelsHidden().fixedSize()
    }
  }
}

extension Store {
  func quickSave(_ image: CGImage, _ config: Export) throws -> URL {
    try Codec.save(image, config.fitting(image))
  }
}

extension Export {
  func fitting(_ image: CGImage) -> Export {
    var opt = self
    if (format == "WEBP" && max(image.width, image.height) > 16383)
      || (format == "JPEG" && max(image.width, image.height) > 65500)
    {
      opt.format = "PNG"
    }
    return opt
  }
}

extension Editor {
  func changeBoard(_ mode: BoardMode) {
    if mode == .original {
      if let original { session.document.source = original }
      original = nil
    } else {
      guard let c = RenderPipeline.bitmap(image.width, image.height) else { return }
      if mode == .white {
        c.setFillColor(CGColor.white)
        c.fill(full)
      }
      guard let frame = c.makeImage() else { return }
      if original == nil { original = image }
      session.document.source = frame
    }
    board = mode
    needsDisplay = true
  }
  func finish(_ action: OutputAction, prompt: @MainActor (String, String, String) -> Bool = confirm)
  {
    guard !app.busy, maskTask == nil, initial == nil, moving == nil, !erasing else { return }
    guard !picker, !performSelectionAction() else { return }
    if inlineText != nil { commitInlineText() }
    // A keyboard output can arrive while a tool is still drawing. Make its
    // mask visible to both the replacement policy and editable snapshot.
    if draft?.tool == .polyline { finishPolyline() } else if draft != nil { commit() }
    guard let cropped = crop(), let initialImg = frameStyle.render(cropped) else {
      alert(tr("无法合成图片，请缩小选区后重试。", "無法合成圖片，請縮小選取範圍後重試。", "Could not render the image. Try a smaller area."))
      return
    }
    guard approveReplacement(prompt) else { return }
    let replacing = masked && (sourceID != nil || sourcePin != nil)
    app.busy = true
    let rect = (selection ?? hover).integral.intersection(full)
    let cornerTarget = windowCornerTarget(for: rect)
    let hasAnnotations = !marks.isEmpty
    let limit = defaults.bool(forKey: "history") ? defaults.integer(forKey: "limit") : 0
    let snapshot =
      defaults.bool(forKey: "editableHistory") && (limit > 0 || replacing)
      ? session.snapshot(rect, style: frameStyle) : nil
    let request = app.interactive
    let automated = request != nil
    let hidden =
      !automated && (action == .save || action == .external)
      ? app.panels.filter { $0.isVisible } : []
    hidden.forEach { $0.orderOut(nil) }
    Task { @MainActor in
      guard !automated || app.interactive === request else { return }
      defer {
        if app.panels.contains(where: { $0.contentView === self }) {
          app.busy = false
          hidden.forEach { $0.orderFrontRegardless() }
          self.window?.makeKey()
        }
      }
      var img = initialImg
      if let cornerTarget,
        let maskedCropped = await applyWindowCornerMask(
          to: cropped, rect: rect, target: cornerTarget, preferMaskEdgeRGB: !hasAnnotations),
        let rendered = frameStyle.render(maskedCropped)
      {
        img = rendered
      }
      let config = Export().fitting(img)
      let display = NSImage(
        cgImage: img,
        size: NSSize(
          width: CGFloat(img.width) / session.document.scale,
          height: CGFloat(img.height) / session.document.scale))
      var revision: String? = limit > 0 ? UUID().uuidString.lowercased() : nil
      var recorded = false
      do {
        let target = !automated && action == .external ? ImageTransfer.target() : nil
        if !automated && action == .external && target == nil { return }
        let destination = !automated && action == .save ? config.destination() : nil
        if !automated && action == .save && destination == nil { return }
        if replacing {
          revision = try await replaceSources(
            with: img, display: display, snapshot: snapshot, limit: limit)
          recorded = true
        }
        if automated { try await app.returnImage(img) }
        if let destination { try await Store.shared.export(img, config, to: destination) }
        if !automated && action == .quick { _ = try await Store.shared.quickSave(img, config) }
        switch action {
        case .save, .quick: break
        case .external:
          if let target { try await ImageTransfer.open(img, with: target) }
        case .copy, .copyFile, .pin:
          if automated { break }
          if action != .pin {
            try await ImageTransfer.copy(img, size: display.size, withFile: action == .copyFile)
          } else {
            // A pin can be edited as soon as it appears. Make its revision
            // available before that edit could race a slow automatic export.
            if !recorded, let id = revision {
              do {
                try await Store.shared.add(img, limit: limit, id: id, snapshot: snapshot)
                NotificationCenter.default.post(name: .shotsChanged, object: nil)
              } catch {
                revision = nil
                alert(error.localizedDescription)
              }
              recorded = true
            }
            let inset = CGFloat(frameStyle.padding)
            let point = CGPoint(x: rect.minX - inset, y: rect.minY - inset)
            if !(replacing && sourcePin != nil) {
              app.pin(
                display, at: canvas == nil ? session.document.screenPoint(point, in: screen) : nil
              ).sourceID = revision
            }
          }
        }
        if let displayID { CaptureRegion(display: displayID, rect: rect, scale: scale).save() }
        app.end()
      } catch {
        if automated {
          guard app.interactive === request else { return }
          app.complete(CommandReply(error: error))
          app.end()
          return
        }
        alert(error.localizedDescription)
        return
      }
      if !automated && (action == .pin || action == .copy || action == .copyFile)
        && defaults.bool(forKey: "autoExport")
      {
        do { _ = try await Store.shared.quickSave(img, config) } catch {
          alert(error.localizedDescription)
        }
      }
      if limit > 0, !recorded, let revision {
        do {
          try await Store.shared.add(img, limit: limit, id: revision, snapshot: snapshot)
          NotificationCenter.default.post(name: .shotsChanged, object: nil)
        } catch { alert(error.localizedDescription) }
      }
    }
  }

  private func windowCornerTarget(for rect: CGRect) -> (screen: NSScreen, target: ScrollTarget)? {
    guard canvas == nil, board == .original, frameStyle.radius == 0,
      let id = displayID,
      let screen = NSScreen.screens.first(where: { $0.displayID == id }),
      !app.windows.isEmpty
    else { return nil }
    let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
    guard
      let target = WindowCornerMask.targetWindow(
        for: rect, displayFrame: screen.frame, primaryMaxY: primaryMaxY, scale: scale,
        windows: app.windows)
    else { return nil }
    return (screen, target)
  }

  private func applyWindowCornerMask(
    to cropped: CGImage, rect: CGRect, target: (screen: NSScreen, target: ScrollTarget),
    preferMaskEdgeRGB: Bool
  ) async -> CGImage? {
    guard CGPreflightScreenCaptureAccess() else { return nil }
    do {
      let content = try await SCShareableContent.excludingDesktopWindows(
        false, onScreenWindowsOnly: true)
      guard let window = content.windows.first(where: { $0.windowID == target.target.window })
      else { return nil }
      // Abort if the window moved or resized while the user was editing annotations.
      let b = target.target.bounds
      let f = window.frame
      guard abs(f.minX - b.minX) <= 2, abs(f.minY - b.minY) <= 2,
        abs(f.width - b.width) <= 2, abs(f.height - b.height) <= 2
      else { return nil }
      let mask = try await CaptureSession.captureWindow(
        window, on: target.screen, scale: scale, cursor: false, rect: rect)
      return WindowCornerMask.apply(
        to: cropped, mask: mask, scale: scale, preferMaskEdgeRGB: preferMaskEdgeRGB)
    } catch {
      return nil
    }
  }
}

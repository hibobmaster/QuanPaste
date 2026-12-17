import AppKit
import OSLog
import ScreenCaptureKit
import SwiftUI

package enum OutputAction { case copy, copyFile, external, pin, save, quick }
package enum BoardMode: CaseIterable {
  case original, white, clear
  var label: String {
    switch self {
    case .original: return tr("output.original")
    case .white: return tr("output.whiteboard")
    case .clear: return tr("output.transparent_board")
    }
  }
}
package struct FrameStyle: Codable, Equatable {
  var radius: Int = 0
  var border: Int = 0
  var shadow = false
  init(_ prefs: UserDefaults = AppEnvironment.current.preferences) {
    radius = min(128, max(0, prefs.integer(forKey: "cornerRadius")))
    border = min(32, max(0, prefs.integer(forKey: "border")))
    shadow = prefs.bool(forKey: "shadow")
  }
  package static var plain: Self {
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
    SettingsControl(tr("output.auto_save_on_copy")) {
      Toggle("", isOn: $auto).labelsHidden().toggleStyle(.switch).controlSize(.small)
    }
    Divider()
    SettingsControl(tr("output.frame")) {
      HStack(spacing: 12) {
        picker(tr("output.radius"), $radius, [0, 4, 8, 12, 16, 24, 32, 48, 64])
        picker(tr("output.border"), $border, [0, 1, 2, 4, 8, 12, 16, 24, 32])
        Toggle(tr("capture.shadow"), isOn: $shadow)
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

package extension Editor {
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
  func finish(_ action: OutputAction, prompt: @MainActor (String, String, String) -> Bool = confirm) {
    let agent = environment.agent
    let prefs = environment.preferences
    let store = environment.store
    guard !agent.busy, maskTask == nil, initial == nil, moving == nil, !erasing else { return }
    guard !picker, !performSelectionAction() else { return }
    if inlineText != nil { commitInlineText() }
    // A keyboard output can arrive while a tool is still drawing. Make its
    // mask visible to both the replacement policy and editable snapshot.
    if draft?.tool == .polyline { finishPolyline() } else if draft != nil { commit() }
    guard let cropped = crop(), let initialImg = frameStyle.render(cropped) else {
      Log.export.error("Could not render cropped image for output")
      alert(tr("output.could_not_render_the"))
      return
    }
    guard approveReplacement(prompt) else { return }
    let replacing = masked && (sourceID != nil || sourcePin != nil)
    agent.busy = true
    let rect = (selection ?? hover).integral.intersection(full)
    let cornerTarget = windowCornerTarget(for: rect)
    let hasAnnotations = !marks.isEmpty
    let limit = prefs.bool(forKey: "history") ? prefs.integer(forKey: "limit") : 0
    let snapshot =
      prefs.bool(forKey: "editableHistory") && (limit > 0 || replacing)
      ? session.snapshot(rect, style: frameStyle) : nil
    let request = agent.interactive
    let automated = request != nil
    let hidden =
      !automated && (action == .save || action == .external)
      ? agent.panels.filter { $0.isVisible } : []
    hidden.forEach { $0.orderOut(nil) }
    Task { @MainActor in
      guard !automated || agent.interactive === request else { return }
      defer {
        if agent.panels.contains(where: { $0.contentView === self }) {
          agent.busy = false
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
      var config = Export(environment: environment).fitting(img)
      let display = NSImage(
        cgImage: img,
        size: NSSize(
          width: CGFloat(img.width) / session.document.scale,
          height: CGFloat(img.height) / session.document.scale))
      var revision: String? = limit > 0 ? UUID().uuidString.lowercased() : nil
      var recorded = false
      do {
        let target = !automated && action == .external ? ImageTransfer.target(preferences: prefs) : nil
        if !automated && action == .external && target == nil { return }
        let destination =
          !automated && action == .save
          ? config.destination(preferences: prefs, defaultPicturesPath: environment.picturesPath)
          : nil
        if !automated && action == .save && destination == nil { return }
        #if QUAN_SANDBOX
          if !automated && action == .quick, !config.authorizeIfNeeded(preferences: prefs) {
            return
          }
        #endif
        if replacing {
          revision = try await replaceSources(
            with: img, display: display, snapshot: snapshot, limit: limit, store: store)
          recorded = true
        }
        if automated { try await agent.returnImage(img) }
        if let destination { try await store.export(img, config, to: destination, prefs: prefs) }
        if !automated && action == .quick { _ = try await store.quickSave(img, config) }
        switch action {
        case .save, .quick: break
        case .external:
          if let target {
            try await ImageTransfer.open(
              img, with: target, preferences: prefs, directory: environment.transfersDirectory)
          }
        case .copy, .copyFile, .pin:
          if automated { break }
          if action != .pin {
            try await ImageTransfer.copy(
              img, size: display.size, withFile: action == .copyFile, preferences: prefs,
              directory: environment.transfersDirectory, to: environment.pasteboard)
          } else {
            // A pin can be edited as soon as it appears. Make its revision
            // available before that edit could race a slow automatic export.
            if !recorded, let id = revision {
              do {
                try await store.add(img, limit: limit, id: id, snapshot: snapshot)
                NotificationCenter.default.post(name: .shotsChanged, object: nil)
              } catch {
                Log.export.error(
                  "Failed adding pinned capture to history: \(error.localizedDescription, privacy: .public)")
                revision = nil
                alert(error.localizedDescription)
              }
              recorded = true
            }
            let inset = CGFloat(frameStyle.padding)
            let point = CGPoint(x: rect.minX - inset, y: rect.minY - inset)
            if !(replacing && sourcePin != nil) {
              agent.pin(
                display, at: canvas == nil ? session.document.screenPoint(point, in: screen) : nil
              ).sourceID = revision
            }
          }
        }
        if let displayID { CaptureRegion(display: displayID, rect: rect, scale: scale).save(prefs) }
        agent.end()
      } catch {
        Log.export.error("Output action failed: \(error.localizedDescription, privacy: .public)")
        if automated {
          guard agent.interactive === request else { return }
          agent.complete(CommandReply(error: error))
          agent.end()
          return
        }
        alert(error.localizedDescription)
        return
      }
      if !automated && (action == .pin || action == .copy || action == .copyFile)
        && prefs.bool(forKey: "autoExport")
      {
        var canAutoExport = true
        #if QUAN_SANDBOX
          canAutoExport = config.authorizeIfNeeded(preferences: prefs)
        #endif
        if canAutoExport {
          do { _ = try await store.quickSave(img, config) } catch {
            Log.export.error("Auto-export quickSave failed: \(error.localizedDescription, privacy: .public)")
            alert(error.localizedDescription)
          }
        }
      }
      if limit > 0, !recorded, let revision {
        do {
          try await store.add(img, limit: limit, id: revision, snapshot: snapshot)
          NotificationCenter.default.post(name: .shotsChanged, object: nil)
        } catch {
          Log.export.error("Failed adding capture to history: \(error.localizedDescription, privacy: .public)")
          alert(error.localizedDescription)
        }
      }
    }
  }

  private func windowCornerTarget(for rect: CGRect) -> (screen: NSScreen, target: ScrollTarget)? {
    guard canvas == nil, board == .original, frameStyle.radius == 0,
      let id = displayID,
      let screen = NSScreen.screens.first(where: { $0.displayID == id }),
      !environment.agent.windows.isEmpty
    else { return nil }
    let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
    guard
      let target = WindowCornerMask.targetWindow(
        for: rect, displayFrame: screen.frame, primaryMaxY: primaryMaxY, scale: scale,
        windows: environment.agent.windows)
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

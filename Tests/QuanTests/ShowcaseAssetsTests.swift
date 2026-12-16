import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest

@testable import Quan

final class ShowcaseAssetsTests: XCTestCase {
  @MainActor func testGenerateShowcaseAssetsWhenRequested() async throws {
    guard let dirPath = ProcessInfo.processInfo.environment["QUANPASTE_SHOWCASE_DIR"],
      !dirPath.isEmpty
    else { return }

    _ = NSApplication.shared
    let prefs = AppEnvironment.current.preferences
    let previousLang = prefs.object(forKey: AppLanguage.preferenceKey)
    prefs.set(AppLanguage.en.rawValue, forKey: AppLanguage.preferenceKey)
    defer {
      if let previousLang {
        prefs.set(previousLang, forKey: AppLanguage.preferenceKey)
      } else {
        prefs.removeObject(forKey: AppLanguage.preferenceKey)
      }
    }

    let outputDir = URL(fileURLWithPath: dirPath)
    try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

    try await generateCaptureAnnotatePNG(to: outputDir.appendingPathComponent("capture-annotate.png"))
    try await generateScrollCaptureGIF(to: outputDir.appendingPathComponent("scroll-capture.gif"))
    try await generatePinDesktopPNG(to: outputDir.appendingPathComponent("pin-desktop.png"))
    try await generateSensitiveRedactionGIF(
      to: outputDir.appendingPathComponent("sensitive-redaction.gif"))
  }

  // MARK: - 1. Capture & Annotate PNG

  @MainActor private func generateCaptureAnnotatePNG(to url: URL) async throws {
    let size = CGSize(width: 1000, height: 640)
    let scale: CGFloat = 2
    let backdrop = try makeEditorBackdropImage(
      size: size, scale: scale,
      windowFrame: CGRect(x: 110, y: 120, width: 780, height: 440),
      mode: .releaseDashboard)

    let frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(
      contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .darkAqua)
    defer { window.close() }

    let editor = Editor(backdrop, frame, false)
    var frameStyle = FrameStyle.plain
    frameStyle.radius = 16
    frameStyle.border = 0
    frameStyle.shadow = true
    editor.frameStyle = frameStyle
    // Selection matches the rounded app window in pixel coordinates (bottom-left origin).
    let sel = CGRect(x: 220, y: 240, width: 1560, height: 880)
    editor.selection = sel

    var rectStyle = AnnotationStyle(rgb: 0x3B82F6, opacity: 1, width: 3)
    rectStyle.radius = 12
    let highlightRect = Annotation(
      tool: .rounded,
      points: [CGPoint(x: 292, y: 620), CGPoint(x: 852, y: 892)],
      style: rectStyle)

    let badgeStyle = AnnotationStyle(rgb: 0xF97316, opacity: 1, fontSize: 16)
    let stepBadge = Annotation(
      tool: .number,
      points: [CGPoint(x: 292, y: 892)],
      text: "1",
      style: badgeStyle)

    let arrowStyle = AnnotationStyle(rgb: 0xFF3B30, opacity: 1, width: 3.5)
    let arrow = Annotation(
      tool: .arrow,
      points: [CGPoint(x: 1110, y: 756), CGPoint(x: 866, y: 756)],
      style: arrowStyle)

    var textStyle = AnnotationStyle(rgb: 0xFFFFFF, opacity: 1, fontSize: 16, bold: true)
    textStyle.background = true
    textStyle.backgroundRGB = 0x1D4ED8
    textStyle.radius = 8
    let callout = Annotation(
      tool: .text,
      points: [CGPoint(x: 1128, y: 738)],
      text: "Native rounded window\n& inline rich text",
      style: textStyle)

    editor.marks = [highlightRect, stepBadge, arrow, callout]
    editor.tool = .text
    editor.session.selected = [callout.id]
    editor.pointerInside = false

    window.contentView = editor
    window.orderBack(nil)
    try await Task.sleep(for: .milliseconds(80))
    editor.pointerInside = false

    let rendered = try snapshotView(editor, scale: 1)
    try writePNG(rendered, to: url)
  }

  // MARK: - 2. Vertical Scrolling Capture GIF

  @MainActor private func generateScrollCaptureGIF(to url: URL) async throws {
    let canvasSize = CGSize(width: 920, height: 540)
    let docWidth: CGFloat = 520
    let docTotalHeight: CGFloat = 1800
    let viewportHeight: CGFloat = 390
    let tallDoc = try makeScrollableDocumentImage(
      width: Int(docWidth * 2), height: Int(docTotalHeight * 2), scale: 2)

    guard let screen = NSScreen.screens.first else {
      throw NSError(domain: "ShowcaseAssetsTests", code: 1)
    }

    let noopDriver = ScrollDriver(
      available: { _, _ in true },
      advance: { _, _, _ in true },
      accessState: { .granted },
      promptPermission: { _ in false })
    let controller = ScrollController(
      display: screen,
      rect: CGRect(x: 0, y: 0, width: docWidth * 2, height: viewportHeight * 2),
      driver: noopDriver)
    controller.automatic = true
    controller.ready = true

    let panelHost = NSHostingView(
      rootView: ScrollControls(model: controller)
        .background(
          RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color(nsColor: .windowBackgroundColor).opacity(0.94))
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(8)
        .background(Color.clear))
    let panelWin = NSWindow(
      contentRect: CGRect(x: 20, y: 20, width: ScrollController.panelWidth + 16, height: 424),
      styleMask: [.borderless], backing: .buffered, defer: false)
    panelWin.isReleasedWhenClosed = false
    panelWin.isOpaque = false
    panelWin.backgroundColor = .clear
    panelWin.appearance = NSAppearance(named: .darkAqua)
    panelWin.contentView = panelHost
    panelWin.orderBack(nil)
    defer { panelWin.close() }

    let offsets: [CGFloat] = [0, 170, 340, 510, 680, 850, 1020, 1180]
    var frames: [(image: CGImage, delay: Double)] = []

    for (index, offsetPt) in offsets.enumerated() {
      let frameCount = index + 1
      let stitchedPx = Int((viewportHeight + offsetPt) * 2)
      controller.frames = frameCount
      controller.stitchedHeight = stitchedPx
      controller.canUndo = frameCount > 1
      controller.undoCount = min(8, max(0, frameCount - 1))
      controller.info = "\(frameCount) frames · \(stitchedPx) px"
      controller.hint =
        index == offsets.count - 1
        ? L10n.tr("scroll.finish_and_edit_return", language: .en)
        : L10n.tr("scroll.scroll_down_smoothly_in", language: .en)

      let tailHeightPt = min(viewportHeight + offsetPt, 620)
      let tailY = max(0, Int((docTotalHeight - (offsetPt + viewportHeight)) * 2))
      let tailH = Int(tailHeightPt * 2)
      if let croppedTail = tallDoc.cropping(
        to: CGRect(
          x: 0,
          y: tallDoc.height - tailY - tailH,
          width: tallDoc.width,
          height: tailH))
      {
        controller.preview = NSImage(
          cgImage: croppedTail, size: CGSize(width: docWidth, height: tailHeightPt))
      }

      panelHost.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(45))
      let panelImage = try snapshotView(panelHost, scale: 1)

      let composed = try composeScrollSceneFrame(
        canvasSize: canvasSize,
        tallDoc: tallDoc,
        docSize: CGSize(width: docWidth, height: docTotalHeight),
        viewportHeight: viewportHeight,
        scrollOffsetPt: offsetPt,
        panelImage: panelImage)
      let delay = index == offsets.count - 1 ? 1.5 : 0.45
      frames.append((composed, delay))
    }

    try writeAnimatedGIF(frames, to: url)
  }

  // MARK: - 3. Desktop Pin & Color Card PNG

  @MainActor private func generatePinDesktopPNG(to url: URL) async throws {
    let canvasSize = CGSize(width: 1000, height: 600)
    let cardSize = CGSize(width: 440, height: 300)
    let snippetCG = try makePinnedSnippetImage(size: cardSize, scale: 2)
    let snippetImage = NSImage(cgImage: snippetCG, size: cardSize)

    let primaryPin = Pin(snippetImage)
    primaryPin.frame = CGRect(origin: .zero, size: cardSize)
    if let enterEvent = NSEvent.enterExitEvent(
      with: .mouseEntered,
      location: CGPoint(x: 20, y: 20),
      modifierFlags: [],
      timestamp: 0,
      windowNumber: 0,
      context: nil,
      eventNumber: 0,
      trackingNumber: 0,
      userData: nil)
    {
      primaryPin.mouseEntered(with: enterEvent)
    }

    let blueSwatch = Pin(Pin.swatch(0x3B82F6, format: 0))
    blueSwatch.card = 0x3B82F6
    blueSwatch.frame = CGRect(origin: .zero, size: CGSize(width: 264, height: 92))

    let indigoSwatch = Pin(Pin.swatch(0x6366F1, format: 1))
    indigoSwatch.card = 0x6366F1
    indigoSwatch.frame = CGRect(origin: .zero, size: CGSize(width: 264, height: 92))

    let pinWin = NSWindow(
      contentRect: CGRect(origin: .zero, size: cardSize),
      styleMask: [.borderless], backing: .buffered, defer: false)
    pinWin.isReleasedWhenClosed = false
    pinWin.contentView = primaryPin
    pinWin.orderBack(nil)
    defer { pinWin.close() }

    let blueWin = NSWindow(
      contentRect: blueSwatch.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    blueWin.isReleasedWhenClosed = false
    blueWin.contentView = blueSwatch
    blueWin.orderBack(nil)
    defer { blueWin.close() }

    let indigoWin = NSWindow(
      contentRect: indigoSwatch.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    indigoWin.isReleasedWhenClosed = false
    indigoWin.contentView = indigoSwatch
    indigoWin.orderBack(nil)
    defer { indigoWin.close() }

    try await Task.sleep(for: .milliseconds(60))

    let primarySnap = try snapshotView(primaryPin, scale: 1)
    let blueSnap = try snapshotView(blueSwatch, scale: 1)
    let indigoSnap = try snapshotView(indigoSwatch, scale: 1)

    let finalImg = try composePinDesktopScene(
      canvasSize: canvasSize,
      primaryPin: (primarySnap, CGRect(x: 84, y: 120, width: cardSize.width, height: cardSize.height)),
      blueCard: (blueSnap, CGRect(x: 610, y: 318, width: 264, height: 92)),
      indigoCard: (indigoSnap, CGRect(x: 610, y: 194, width: 264, height: 92)))
    try writePNG(finalImg, to: url)
  }

  // MARK: - 4. Sensitive Info Redaction GIF

  @MainActor private func generateSensitiveRedactionGIF(to url: URL) async throws {
    let size = CGSize(width: 960, height: 580)
    let scale: CGFloat = 2
    let winFrame = CGRect(x: 110, y: 124, width: 740, height: 396)
    let (backdrop, maskPixelRects) = try makeSensitiveDocumentBackdrop(
      size: size, scale: scale, windowFrame: winFrame)

    let frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(
      contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .darkAqua)
    defer { window.close() }

    let editor = Editor(backdrop, frame, false)
    editor.selection = CGRect(
      x: winFrame.minX * scale, y: winFrame.minY * scale,
      width: winFrame.width * scale, height: winFrame.height * scale)
    editor.tool = .move
    editor.pointerInside = false
    window.contentView = editor
    window.orderBack(nil)
    try await Task.sleep(for: .milliseconds(60))
    editor.pointerInside = false

    // Frame 1: Unredacted capture with toolbar.
    let f1 = try snapshotView(editor, scale: 1)

    // Frame 2: Scanning banner.
    editor.maskInfo = L10n.tr("redaction.scanning_esc_cancels", language: .en)
    editor.pointerInside = false
    editor.needsDisplay = true
    try await Task.sleep(for: .milliseconds(40))
    editor.pointerInside = false
    let f2 = try snapshotView(editor, scale: 1)

    // Frame 3: Solid black masks applied (run live detector first, fall back to exact row bounds).
    var masks = maskPixelRects.map {
      Annotation(tool: .redact, points: [CGPoint(x: $0.minX, y: $0.minY), CGPoint(x: $0.maxX, y: $0.maxY)])
    }
    if let sel = editor.selection, let cropped = editor.crop() {
      let detected = try? await RecognitionService.shared.detect(
        cropped, in: sel, using: SensitiveDetector())
      if let detected, detected.count >= maskPixelRects.count {
        masks = detected
      }
    }

    editor.marks = masks
    editor.maskInfo = L10n.tr("redaction.masked_tab_to_review", masks.count, language: .en)
    editor.pointerInside = false
    editor.needsDisplay = true
    try await Task.sleep(for: .milliseconds(40))
    editor.pointerInside = false
    let f3 = try snapshotView(editor, scale: 1)

    // Frame 4: First redaction mask highlighted for Tab review.
    if let first = masks.first {
      editor.session.selected = [first.id]
      editor.maskInfo = L10n.tr("redaction.mask_tab_for_next", 1, masks.count, language: .en)
      editor.pointerInside = false
      editor.needsDisplay = true
      try await Task.sleep(for: .milliseconds(40))
      editor.pointerInside = false
    }
    let f4 = try snapshotView(editor, scale: 1)

    try writeAnimatedGIF(
      [(f1, 1.4), (f2, 0.7), (f3, 1.1), (f4, 1.8)],
      to: url)
  }

  // MARK: - Scene Drawing Helpers

  private enum BackdropMode {
    case releaseDashboard
  }

  private func makeEditorBackdropImage(
    size: CGSize, scale: CGFloat, windowFrame: CGRect, mode: BackdropMode
  ) throws -> CGImage {
    let pxW = Int(size.width * scale)
    let pxH = Int(size.height * scale)
    guard let ctx = RenderPipeline.bitmap(pxW, pxH) else {
      throw CocoaError(.fileWriteUnknown)
    }
    ctx.scaleBy(x: scale, y: scale)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    drawStudioWallpaper(in: CGRect(origin: .zero, size: size))
    drawMockMacWindow(in: windowFrame, title: "QuanPaste — Release Checklist.md", dark: false)

    // Inside window content (bottom-left origin).
    let cardRect = CGRect(
      x: windowFrame.minX + 36, y: windowFrame.minY + 190,
      width: 280, height: 136)
    NSColor(calibratedRed: 0.94, green: 0.97, blue: 1.0, alpha: 1).setFill()
    let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: 12, yRadius: 12)
    cardPath.fill()
    NSColor(calibratedRed: 0.78, green: 0.87, blue: 0.99, alpha: 1).setStroke()
    cardPath.lineWidth = 1.2
    cardPath.stroke()

    let cardTitle = "Smart Window Detection"
    cardTitle.draw(
      at: CGPoint(x: cardRect.minX + 18, y: cardRect.maxY - 38),
      withAttributes: [
        .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
        .foregroundColor: NSColor(calibratedRed: 0.11, green: 0.24, blue: 0.56, alpha: 1),
      ])
    let cardBody = "Auto-detects windows & subviews\nwith native transparent corners.\nZero cloud sync or telemetry."
    cardBody.draw(
      in: CGRect(x: cardRect.minX + 18, y: cardRect.minY + 18, width: 244, height: 68),
      withAttributes: [
        .font: NSFont.systemFont(ofSize: 12.5, weight: .regular),
        .foregroundColor: NSColor(calibratedRed: 0.24, green: 0.30, blue: 0.42, alpha: 1),
      ])

    // Bottom metric pills inside window.
    let chips: [(String, String, NSColor)] = [
      ("OCR", "Apple Vision · Local", NSColor(calibratedRed: 0.06, green: 0.46, blue: 0.90, alpha: 1)),
      ("Privacy", "11 Offline Redaction Rules", NSColor(calibratedRed: 0.10, green: 0.55, blue: 0.38, alpha: 1)),
      ("History", "SQLite + FTS5 Search", NSColor(calibratedRed: 0.43, green: 0.27, blue: 0.85, alpha: 1)),
    ]
    for (idx, chip) in chips.enumerated() {
      let x = windowFrame.minX + 36 + CGFloat(idx) * 238
      let r = CGRect(x: x, y: windowFrame.minY + 50, width: 222, height: 96)
      NSColor(white: 0.965, alpha: 1).setFill()
      NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10).fill()
      chip.0.draw(
        at: CGPoint(x: r.minX + 14, y: r.maxY - 30),
        withAttributes: [
          .font: NSFont.systemFont(ofSize: 11.5, weight: .bold),
          .foregroundColor: chip.2,
        ])
      chip.1.draw(
        in: CGRect(x: r.minX + 14, y: r.minY + 14, width: 194, height: 42),
        withAttributes: [
          .font: NSFont.systemFont(ofSize: 13, weight: .medium),
          .foregroundColor: NSColor(white: 0.18, alpha: 1),
        ])
    }

    guard let image = ctx.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    return image
  }

  private func makeScrollableDocumentImage(width: Int, height: Int, scale: CGFloat) throws -> CGImage {
    guard let ctx = RenderPipeline.bitmap(width, height) else {
      throw CocoaError(.fileWriteUnknown)
    }
    ctx.scaleBy(x: scale, y: scale)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    let ptW = CGFloat(width) / scale
    let ptH = CGFloat(height) / scale
    NSColor(calibratedRed: 0.98, green: 0.985, blue: 0.995, alpha: 1).setFill()
    CGRect(x: 0, y: 0, width: ptW, height: ptH).fill()

    let itemCount = 24
    let rowHeight: CGFloat = 68
    let accents: [NSColor] = [
      .systemBlue, .systemIndigo, .systemTeal, .systemOrange, .systemPurple, .systemGreen,
    ]
    let titles = [
      "Window & Subview Snap",
      "Vertical Scroll Stitching",
      "Inline Rich Text Editor",
      "System Font Picker",
      "Offline Sensitive Redaction",
      "Apple Vision OCR & Barcodes",
      "Floating Desktop Pins",
      "SQLite FTS5 History",
    ]
    for i in 0..<itemCount {
      let y = ptH - CGFloat(i + 1) * rowHeight - 24
      let card = CGRect(x: 20, y: y + 8, width: ptW - 40, height: rowHeight - 14)
      NSColor.white.setFill()
      let p = NSBezierPath(roundedRect: card, xRadius: 10, yRadius: 10)
      p.fill()
      NSColor(white: 0.89, alpha: 1).setStroke()
      p.lineWidth = 1
      p.stroke()

      let accent = accents[i % accents.count]
      accent.setFill()
      NSBezierPath(ovalIn: CGRect(x: card.minX + 14, y: card.midY - 12, width: 24, height: 24)).fill()

      let num = String(format: "%02d", i + 1)
      num.draw(
        at: CGPoint(x: card.minX + 19, y: card.midY - 7),
        withAttributes: [
          .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .bold),
          .foregroundColor: NSColor.white,
        ])

      let heading = "\(titles[i % titles.count]) · #\(i + 1)"
      heading.draw(
        at: CGPoint(x: card.minX + 50, y: card.midY + 2),
        withAttributes: [
          .font: NSFont.systemFont(ofSize: 13.5, weight: .semibold),
          .foregroundColor: NSColor(white: 0.12, alpha: 1),
        ])

      let sub = "Adaptive step planner · live tail preview · instant stitch"
      sub.draw(
        at: CGPoint(x: card.minX + 50, y: card.midY - 15),
        withAttributes: [
          .font: NSFont.systemFont(ofSize: 11, weight: .regular),
          .foregroundColor: NSColor(white: 0.45, alpha: 1),
        ])
    }

    guard let image = ctx.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    return image
  }

  @MainActor private func composeScrollSceneFrame(
    canvasSize: CGSize,
    tallDoc: CGImage,
    docSize: CGSize,
    viewportHeight: CGFloat,
    scrollOffsetPt: CGFloat,
    panelImage: CGImage
  ) throws -> CGImage {
    let scale: CGFloat = 2
    guard let ctx = RenderPipeline.bitmap(Int(canvasSize.width * scale), Int(canvasSize.height * scale))
    else { throw CocoaError(.fileWriteUnknown) }
    ctx.scaleBy(x: scale, y: scale)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    drawStudioWallpaper(in: CGRect(origin: .zero, size: canvasSize))

    let winRect = CGRect(x: 54, y: 46, width: docSize.width, height: viewportHeight + 48)
    drawMockMacWindow(in: winRect, title: "Release Notes — Documentation", dark: false)

    let viewportRect = CGRect(x: winRect.minX, y: winRect.minY + 8, width: docSize.width, height: viewportHeight)
    let cropY = max(0, Int((docSize.height - (scrollOffsetPt + viewportHeight)) * 2))
    let cropH = Int(viewportHeight * 2)
    if let slice = tallDoc.cropping(
      to: CGRect(x: 0, y: tallDoc.height - cropY - cropH, width: tallDoc.width, height: cropH))
    {
      ctx.saveGState()
      ctx.clip(to: viewportRect)
      ctx.draw(slice, in: viewportRect)
      ctx.restoreGState()
    }

    // Active blue capture region border matching ScrollRegionBorder.
    NSColor.systemBlue.setStroke()
    let border = NSBezierPath(rect: viewportRect.insetBy(dx: 1, dy: 1))
    border.lineWidth = 2.5
    border.stroke()

    // Draw the real SwiftUI ScrollControls panel on the right.
    let panelSize = CGSize(width: ScrollController.panelWidth + 16, height: 424)
    let panelOrigin = CGPoint(x: winRect.maxX + 26, y: (canvasSize.height - panelSize.height) / 2)
    ctx.saveGState()
    ctx.setShadow(
      offset: CGSize(width: 0, height: -8), blur: 20,
      color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.draw(panelImage, in: CGRect(origin: panelOrigin, size: panelSize))
    ctx.restoreGState()

    guard let image = ctx.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    return image
  }

  private func makePinnedSnippetImage(size: CGSize, scale: CGFloat) throws -> CGImage {
    guard let ctx = RenderPipeline.bitmap(Int(size.width * scale), Int(size.height * scale))
    else { throw CocoaError(.fileWriteUnknown) }
    ctx.scaleBy(x: scale, y: scale)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    let rect = CGRect(origin: .zero, size: size)
    NSColor(calibratedRed: 0.11, green: 0.13, blue: 0.19, alpha: 1).setFill()
    rect.fill()

    // Window header dots.
    let dots: [NSColor] = [
      NSColor(calibratedRed: 1.0, green: 0.37, blue: 0.34, alpha: 1),
      NSColor(calibratedRed: 1.0, green: 0.74, blue: 0.18, alpha: 1),
      NSColor(calibratedRed: 0.15, green: 0.79, blue: 0.25, alpha: 1),
    ]
    for (idx, dot) in dots.enumerated() {
      dot.setFill()
      NSBezierPath(ovalIn: CGRect(x: 16 + CGFloat(idx) * 18, y: size.height - 26, width: 10, height: 10))
        .fill()
    }

    "Pinned Reference · 85%".draw(
      at: CGPoint(x: 78, y: size.height - 28),
      withAttributes: [
        .font: NSFont.systemFont(ofSize: 12, weight: .medium),
        .foregroundColor: NSColor(white: 0.72, alpha: 1),
      ])

    let lines: [(String, NSColor)] = [
      ("let config = FrameStyle(", NSColor(calibratedRed: 0.58, green: 0.79, blue: 1.0, alpha: 1)),
      ("  radius: 16,", NSColor(calibratedRed: 0.68, green: 0.94, blue: 0.75, alpha: 1)),
      ("  border: 0,", NSColor(calibratedRed: 0.68, green: 0.94, blue: 0.75, alpha: 1)),
      ("  shadow: true", NSColor(calibratedRed: 0.68, green: 0.94, blue: 0.75, alpha: 1)),
      (")", NSColor(calibratedRed: 0.58, green: 0.79, blue: 1.0, alpha: 1)),
      ("", .white),
      ("// Scroll to resize · ⌥ Scroll for opacity", NSColor(white: 0.58, alpha: 1)),
      ("// Double-click to restore 100%", NSColor(white: 0.58, alpha: 1)),
    ]
    for (idx, line) in lines.enumerated() {
      line.0.draw(
        at: CGPoint(x: 24, y: size.height - 68 - CGFloat(idx) * 26),
        withAttributes: [
          .font: NSFont.monospacedSystemFont(ofSize: 14, weight: .medium),
          .foregroundColor: line.1,
        ])
    }

    guard let image = ctx.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    return image
  }

  private func composePinDesktopScene(
    canvasSize: CGSize,
    primaryPin: (image: CGImage, frame: CGRect),
    blueCard: (image: CGImage, frame: CGRect),
    indigoCard: (image: CGImage, frame: CGRect)
  ) throws -> CGImage {
    let scale: CGFloat = 2
    guard let ctx = RenderPipeline.bitmap(Int(canvasSize.width * scale), Int(canvasSize.height * scale))
    else { throw CocoaError(.fileWriteUnknown) }
    ctx.scaleBy(x: scale, y: scale)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    // Subtle workspace editor background behind floating pins.
    drawStudioWallpaper(in: CGRect(origin: .zero, size: canvasSize))
    let bgWin = CGRect(x: 42, y: 40, width: 916, height: 520)
    drawMockMacWindow(in: bgWin, title: "Workspace — README.md", dark: false)

    for i in 0..<8 {
      let y = bgWin.maxY - 96 - CGFloat(i) * 48
      NSColor(white: 0.93, alpha: 1).setFill()
      let w = CGFloat(340 + (i * 97) % 360)
      NSBezierPath(roundedRect: CGRect(x: bgWin.minX + 36, y: y, width: w, height: 14), xRadius: 5, yRadius: 5)
        .fill()
    }

    // Subtle dim layer so floating pins pop cleanly.
    NSColor.black.withAlphaComponent(0.16).setFill()
    CGRect(origin: .zero, size: canvasSize).fill()

    // Draw floating Pin windows with crisp shadows & subtle translucent frame.
    for item in [primaryPin, blueCard, indigoCard] {
      ctx.saveGState()
      ctx.setShadow(
        offset: CGSize(width: 0, height: -10), blur: 24,
        color: NSColor.black.withAlphaComponent(0.42).cgColor)
      let rounded = CGPath(roundedRect: item.frame, cornerWidth: 10, cornerHeight: 10, transform: nil)
      ctx.addPath(rounded)
      ctx.setFillColor(NSColor.black.cgColor)
      ctx.fillPath()
      ctx.restoreGState()

      ctx.saveGState()
      let clipPath = CGPath(roundedRect: item.frame, cornerWidth: 10, cornerHeight: 10, transform: nil)
      ctx.addPath(clipPath)
      ctx.clip()
      ctx.draw(item.image, in: item.frame)
      ctx.restoreGState()

      NSColor.white.withAlphaComponent(0.28).setStroke()
      let stroke = NSBezierPath(roundedRect: item.frame, xRadius: 10, yRadius: 10)
      stroke.lineWidth = 1
      stroke.stroke()
    }

    // Caption pill for Color Cards.
    let label = "Color Cards · #3B82F6 / rgb(99, 102, 241)"
    let labelAttrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 12, weight: .medium),
      .foregroundColor: NSColor.white,
    ]
    let lw = ceil(label.size(withAttributes: labelAttrs).width) + 20
    let pill = CGRect(x: 610, y: 146, width: lw, height: 26)
    NSColor(white: 0.1, alpha: 0.88).setFill()
    NSBezierPath(roundedRect: pill, xRadius: 7, yRadius: 7).fill()
    label.draw(at: CGPoint(x: pill.minX + 10, y: pill.minY + 5), withAttributes: labelAttrs)

    guard let image = ctx.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    return image
  }

  private func makeSensitiveDocumentBackdrop(
    size: CGSize, scale: CGFloat, windowFrame: CGRect
  ) throws -> (CGImage, [CGRect]) {
    guard let ctx = RenderPipeline.bitmap(Int(size.width * scale), Int(size.height * scale))
    else { throw CocoaError(.fileWriteUnknown) }
    ctx.scaleBy(x: scale, y: scale)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    drawStudioWallpaper(in: CGRect(origin: .zero, size: size))
    drawMockMacWindow(in: windowFrame, title: "Environment Secrets — Staging", dark: false)

    let rows: [(String, String)] = [
      ("API Token", "sk-demo-9876543210abcdef"),
      ("Contact Email", "alex.chen@example.com"),
      ("Support Phone", "+1 (415) 555-0192"),
      ("Endpoint IP", "203.0.113.42"),
    ]
    let labelAttrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 14, weight: .semibold),
      .foregroundColor: NSColor(white: 0.28, alpha: 1),
    ]
    let valueAttrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .medium),
      .foregroundColor: NSColor(white: 0.1, alpha: 1),
    ]

    var pixelRects = [CGRect]()
    for (idx, row) in rows.enumerated() {
      let y = windowFrame.maxY - 108 - CGFloat(idx) * 72
      let rowBox = CGRect(x: windowFrame.minX + 36, y: y, width: windowFrame.width - 72, height: 52)
      NSColor(white: 0.96, alpha: 1).setFill()
      NSBezierPath(roundedRect: rowBox, xRadius: 9, yRadius: 9).fill()

      row.0.draw(at: CGPoint(x: rowBox.minX + 18, y: rowBox.midY - 9), withAttributes: labelAttrs)

      let valueOrigin = CGPoint(x: rowBox.minX + 185, y: rowBox.midY - 10)
      row.1.draw(at: valueOrigin, withAttributes: valueAttrs)
      let vSize = row.1.size(withAttributes: valueAttrs)
      let ptRect = CGRect(
        x: valueOrigin.x - 6, y: valueOrigin.y - 4,
        width: ceil(vSize.width) + 12, height: ceil(vSize.height) + 8)
      pixelRects.append(
        CGRect(
          x: ptRect.minX * scale, y: ptRect.minY * scale,
          width: ptRect.width * scale, height: ptRect.height * scale))
    }

    guard let image = ctx.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    return (image, pixelRects)
  }

  private func drawStudioWallpaper(in rect: CGRect) {
    let gradient = NSGradient(colors: [
      NSColor(calibratedRed: 0.13, green: 0.19, blue: 0.36, alpha: 1),
      NSColor(calibratedRed: 0.21, green: 0.27, blue: 0.50, alpha: 1),
      NSColor(calibratedRed: 0.12, green: 0.16, blue: 0.29, alpha: 1),
    ])
    gradient?.draw(in: rect, angle: -28)
  }

  private func drawMockMacWindow(in rect: CGRect, title: String, dark: Bool) {
    let path = NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
    shadow.shadowBlurRadius = 22
    shadow.shadowOffset = NSSize(width: 0, height: -8)
    shadow.set()
    (dark ? NSColor(white: 0.14, alpha: 1) : NSColor.white).setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSColor(white: dark ? 0.28 : 0.85, alpha: 1).setStroke()
    path.lineWidth = 1
    path.stroke()

    let titleBar = CGRect(x: rect.minX, y: rect.maxY - 36, width: rect.width, height: 36)
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    (dark ? NSColor(white: 0.18, alpha: 1) : NSColor(white: 0.96, alpha: 1)).setFill()
    titleBar.fill()
    NSColor(white: dark ? 0.26 : 0.88, alpha: 1).setFill()
    CGRect(x: rect.minX, y: titleBar.minY, width: rect.width, height: 1).fill()
    NSGraphicsContext.restoreGraphicsState()

    let dots: [NSColor] = [
      NSColor(calibratedRed: 1.0, green: 0.37, blue: 0.34, alpha: 1),
      NSColor(calibratedRed: 1.0, green: 0.74, blue: 0.18, alpha: 1),
      NSColor(calibratedRed: 0.15, green: 0.79, blue: 0.25, alpha: 1),
    ]
    for (idx, dot) in dots.enumerated() {
      dot.setFill()
      NSBezierPath(ovalIn: CGRect(x: rect.minX + 14 + CGFloat(idx) * 18, y: rect.maxY - 23, width: 11, height: 11))
        .fill()
    }

    let titleAttrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
      .foregroundColor: dark ? NSColor(white: 0.82, alpha: 1) : NSColor(white: 0.32, alpha: 1),
    ]
    let tSize = title.size(withAttributes: titleAttrs)
    title.draw(
      at: CGPoint(x: rect.midX - tSize.width / 2, y: rect.maxY - 25),
      withAttributes: titleAttrs)
  }

  // MARK: - Image Output

  @MainActor private func snapshotView(_ view: NSView, scale: CGFloat) throws -> CGImage {
    let bounds = view.bounds
    let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: bounds))
    view.cacheDisplay(in: bounds, to: rep)
    if scale == 1, let cg = rep.cgImage {
      return cg
    }
    let cg = try XCTUnwrap(rep.cgImage)
    return cg
  }

  private func writePNG(_ image: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    try data.write(to: url, options: .atomic)
  }

  private func writeAnimatedGIF(_ frames: [(image: CGImage, delay: Double)], to url: URL) throws {
    guard
      let dest = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.gif.identifier as CFString, frames.count, nil)
    else {
      throw CocoaError(.fileWriteUnknown)
    }
    let fileProps =
      [
        kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
      ] as CFDictionary
    CGImageDestinationSetProperties(dest, fileProps)

    for frame in frames {
      let frameProps =
        [
          kCGImagePropertyGIFDictionary: [
            kCGImagePropertyGIFDelayTime: frame.delay,
            kCGImagePropertyGIFUnclampedDelayTime: frame.delay,
          ]
        ] as CFDictionary
      CGImageDestinationAddImage(dest, frame.image, frameProps)
    }

    guard CGImageDestinationFinalize(dest) else {
      throw CocoaError(.fileWriteUnknown)
    }
  }
}

import AppKit
import XCTest

@testable import Quan

final class StyleTests: XCTestCase {
  func testStylePersistenceAndSwatches() throws {
    let name = UUID().uuidString
    let prefs = UserDefaults(suiteName: name)!
    defer { prefs.removePersistentDomain(forName: name) }
    let palette = StylePalette(prefs)
    let style = AnnotationStyle(rgb: 0x007aff, opacity: 0.3, width: 6, filled: true)
    palette.save(style, for: .rectangle)
    XCTAssertEqual(StylePalette(prefs).load(.rectangle), style)
    XCTAssertNotEqual(palette.load(.arrow), style)
    palette.add(0x123456)
    palette.move(0, 7)
    XCTAssertEqual(palette.favorites[7], 0x123456)
    for i in 0...10 { palette.remember(i) }
    palette.remember(7)
    XCTAssertEqual(palette.recent, [7, 10, 9, 8, 6, 5, 4, 3])
  }
  func testStyleBarAndFill() {
    onMain {
      _ = NSApplication.shared
      let bitmap = RenderPipeline.bitmap(320, 260)!
      let editor = Editor(bitmap.makeImage()!, CGRect(x: 0, y: 0, width: 320, height: 260), false)
      editor.selection = CGRect(x: 1, y: 4, width: 180, height: 100)
      editor.tool = .rectangle
      XCTAssertTrue(editor.styleLayout().allSatisfy { editor.bounds.contains($0.1) })
      editor.setFrameSize(NSSize(width: 220, height: 260))
      XCTAssertTrue(editor.styleLayout().allSatisfy { editor.bounds.contains($0.1) })
      XCTAssertEqual(editor.styleLayout().last?.0.title, "…")
      editor.setFrameSize(NSSize(width: 320, height: 260))
      editor.marks = [
        Annotation(
          tool: .rectangle, points: [CGPoint(x: 5, y: 6), CGPoint(x: 50, y: 50)],
          style: AnnotationStyle(rgb: 0x00ff00, opacity: 0.5, filled: true))
      ]
      let color = NSBitmapImageRep(cgImage: editor.crop()!).colorAt(x: 20, y: 80)!
      XCTAssertEqual(color.alphaComponent, 0.5, accuracy: 0.01)
      XCTAssertEqual(color.greenComponent, 1, accuracy: 0.01)
    }
  }

  @MainActor func testSingleColorPickerButtonReplacesDefaultSwatches() throws {
    _ = NSApplication.shared
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    let bitmap = try XCTUnwrap(RenderPipeline.bitmap(800, 400)?.makeImage())
    let editor = Editor(bitmap, CGRect(x: 0, y: 0, width: 800, height: 400), false)
    editor.palette = StylePalette(prefs)
    editor.selection = CGRect(x: 40, y: 40, width: 600, height: 280)

    let coloredTools: [AnnotationTool] = [
      .rectangle, .ellipse, .rounded, .arrow, .line, .brush, .polyline, .highlighter, .text, .number,
    ]
    for tool in coloredTools {
      editor.tool = tool
      let cells = editor.styleCells()
      let colorCells = cells.filter { $0.rgb != nil }
      XCTAssertEqual(colorCells.count, 1, tool.rawValue)
      XCTAssertEqual(cells.first?.rgb, editor.style.rgb, tool.rawValue)
      XCTAssertFalse(cells.contains { $0.title == "+" }, tool.rawValue)
    }

    editor.tool = .rectangle
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 800, pixelsHigh: 400, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    let gfx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = gfx
    editor.drawStyles()
    NSGraphicsContext.restoreGraphicsState()
  }

  @MainActor func testLastSelectedColorRememberedAcrossToolsAndSessions() throws {
    _ = NSApplication.shared
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    let bitmap = try XCTUnwrap(RenderPipeline.bitmap(800, 400)?.makeImage())
    let first = Editor(bitmap, CGRect(x: 0, y: 0, width: 800, height: 400), false)
    first.palette = StylePalette(prefs)
    first.selection = CGRect(x: 40, y: 40, width: 600, height: 280)
    first.tool = .rectangle
    first.setRGB(0x22AA88)

    XCTAssertEqual(first.palette.lastColor, 0x22AA88)
    XCTAssertEqual(first.palette.load(.rectangle).rgb, 0x22AA88)

    let second = Editor(bitmap, CGRect(x: 0, y: 0, width: 800, height: 400), false)
    second.palette = StylePalette(prefs)
    second.selection = CGRect(x: 40, y: 40, width: 600, height: 280)
    second.tool = .rectangle
    XCTAssertEqual(second.style.rgb, 0x22AA88)

    // Uncustomized tools inherit lastColor on next use.
    second.tool = .arrow
    XCTAssertEqual(second.style.rgb, 0x22AA88)

    // Highlighter keeps its dedicated translucent yellow default until customized.
    second.tool = .highlighter
    XCTAssertEqual(second.style.rgb, 0xFFDD00)
  }

  func testHSBColorConversionRoundTrip() {
    for rgb in [0x000000, 0xFFFFFF, 0xFF0000, 0x00FF00, 0x0000FF, 0x22AA88, 0xFF3B30, 0x7F7F7F] {
      let hsb = HSBColor.fromRGB(rgb)
      XCTAssertEqual(hsb.rgb, rgb, String(format: "0x%06X", rgb))
    }
  }

  @MainActor func testNoTipsButtonAndQuickPresetsNestedInWidthMenu() throws {
    _ = NSApplication.shared
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    let bitmap = try XCTUnwrap(RenderPipeline.bitmap(800, 400)?.makeImage())
    let editor = Editor(bitmap, CGRect(x: 0, y: 0, width: 800, height: 400), false)
    editor.palette = StylePalette(prefs)
    editor.selection = CGRect(x: 40, y: 40, width: 600, height: 280)

    let forbidden = [
      tr("笔尖 ▾", "筆尖 ▾", "Tips ▾"), "笔尖 ▾", "筆尖 ▾", "Tips ▾",
    ]
    for tool in AnnotationTool.allCases {
      editor.tool = tool
      let cells = editor.styleCells()
      XCTAssertFalse(cells.contains { forbidden.contains($0.title) }, tool.rawValue)
    }

    // No tool shows quick-switch preset pills (even with legacy tips.<tool> saved)
    // or a Quick presets submenu inside the Width menu.
    let widthPrefix = tr("粗细", "粗細", "Width")
    editor.palette.saveTips(PenTips(widths: [3, 1, 6], active: 0), for: .brush)
    editor.palette.saveTips(PenTips(widths: [2, 1, 3], active: 1), for: .rectangle)
    for strokeTool in [
      AnnotationTool.brush, .highlighter, .rectangle, .ellipse, .rounded, .line, .polyline, .arrow,
    ] {
      editor.tool = strokeTool
      let cells = editor.styleCells()
      XCTAssertEqual(cells.compactMap(\.tip), [-1], strokeTool.rawValue)
      let widthCell = try XCTUnwrap(cells.first { $0.title.hasPrefix(widthPrefix) })
      let menu = NSMenu()
      widthCell.run(menu)
      XCTAssertNil(menu.items.last?.submenu, strokeTool.rawValue)
    }

    // Wheel adjustment on Width cell updates width directly without reading legacy tips.
    for targetTool in [AnnotationTool.brush, .rectangle] {
      editor.tool = targetTool
      let beforeWidth = editor.style.width
      editor.chooseTip(-1, delta: 1)
      XCTAssertEqual(editor.style.width, beforeWidth + 1, targetTool.rawValue)
    }
  }

  @MainActor func testStreamlinedArrowHighlighterAndTextStyleBars() throws {
    _ = NSApplication.shared
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    let bitmap = try XCTUnwrap(RenderPipeline.bitmap(800, 400)?.makeImage())
    let editor = Editor(bitmap, CGRect(x: 0, y: 0, width: 800, height: 400), false)
    editor.palette = StylePalette(prefs)
    editor.selection = CGRect(x: 40, y: 40, width: 600, height: 280)

    // Arrow merges head shape & direction into a single Arrow Style menu.
    editor.tool = .arrow
    let arrowCells = editor.styleCells()
    XCTAssertFalse(arrowCells.contains { $0.title == "↔ ▾" })
    let arrowStyleTitle = tr("箭头样式 ▾", "箭頭樣式 ▾", "Arrow ▾")
    let arrowStyleCell = try XCTUnwrap(arrowCells.first { $0.title == arrowStyleTitle })
    let arrowMenu = NSMenu()
    arrowStyleCell.run(arrowMenu)
    XCTAssertEqual(arrowMenu.items.filter { $0.isSectionHeader }.count, 2)

    // Highlighter omits dashed/dotted stroke selector.
    editor.tool = .highlighter
    let dashTitles = ["━━ ▾", "┅┅ ▾", "··· ▾"]
    XCTAssertFalse(editor.styleCells().contains { dashTitles.contains($0.title) })

    // Text shows [Color, Font, Size, B, I, Opacity, Effects] with no outer Stroke cell.
    editor.tool = .text
    let textCells = editor.styleCells()
    let strokePrefix = tr("描边", "外框", "Stroke")
    XCTAssertFalse(textCells.contains { $0.title.hasPrefix(strokePrefix) })
    XCTAssertEqual(textCells.count, 7)
    XCTAssertEqual(textCells[0].popoverKind, .color)
    XCTAssertEqual(textCells[1].popoverKind, .font)
    XCTAssertEqual(textCells[3].title, "B")
    XCTAssertEqual(textCells[4].title, "I")
    let effectsTitle = tr("效果 ▾", "效果 ▾", "Effects ▾")
    let effectsCell = try XCTUnwrap(textCells.first { $0.title == effectsTitle })
    XCTAssertEqual(effectsCell.popoverKind, .effects)
    let effectsMenu = NSMenu()
    effectsCell.run(effectsMenu)
    XCTAssertEqual(effectsMenu.items.count, 3)
  }

  @MainActor func testFilledShapesHideStrokeWidthControls() throws {
    _ = NSApplication.shared
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    let bitmap = try XCTUnwrap(RenderPipeline.bitmap(800, 400)?.makeImage())
    let editor = Editor(bitmap, CGRect(x: 0, y: 0, width: 800, height: 400), false)
    editor.palette = StylePalette(prefs)
    editor.selection = CGRect(x: 40, y: 40, width: 600, height: 280)

    let widthPrefix = tr("粗细", "粗細", "Width")
    for shapeTool in [AnnotationTool.rectangle, .ellipse, .rounded] {
      editor.tool = shapeTool
      editor.updateStyle { $0.filled = false }
      XCTAssertTrue(editor.styleCells().contains { $0.title.hasPrefix(widthPrefix) })

      editor.updateStyle { $0.filled = true }
      let filledCells = editor.styleCells()
      XCTAssertFalse(filledCells.contains { $0.title.hasPrefix(widthPrefix) })
      XCTAssertTrue(filledCells.compactMap(\.tip).isEmpty)
    }
  }

  func testScrollStepAccumulatorMouseWheelAndTrackpad() {
    var acc = ScrollStepAccumulator()
    // Discrete mouse wheel emits ±1 per non-zero tick and ignores momentum.
    XCTAssertEqual(
      acc.steps(deltaY: 1, precise: false, phase: [], momentum: [], threshold: 10), 1)
    XCTAssertEqual(
      acc.steps(deltaY: -2, precise: false, phase: [], momentum: [], threshold: 10), -1)
    XCTAssertEqual(
      acc.steps(deltaY: 5, precise: false, phase: [], momentum: .changed, threshold: 10), 0)

    // Trackpad accumulates sub-threshold deltas cleanly, retains remainder, ignores momentum.
    XCTAssertEqual(
      acc.steps(deltaY: 4, precise: true, phase: .began, momentum: [], threshold: 10), 0)
    XCTAssertEqual(
      acc.steps(deltaY: 5, precise: true, phase: .changed, momentum: [], threshold: 10), 0)
    XCTAssertEqual(
      acc.steps(deltaY: 4, precise: true, phase: .changed, momentum: [], threshold: 10), 1)
    // Remainder is 3; adding 19 yields 22 -> 2 steps with remainder 2.
    XCTAssertEqual(
      acc.steps(deltaY: 19, precise: true, phase: .changed, momentum: [], threshold: 10), 2)
    XCTAssertEqual(
      acc.steps(deltaY: 20, precise: true, phase: [], momentum: .changed, threshold: 10), 0)
    XCTAssertEqual(
      acc.steps(deltaY: 4, precise: true, phase: .ended, momentum: [], threshold: 10), 0)
    XCTAssertEqual(acc.accumulated, 0)
  }

  @MainActor func testPrimaryScrollTargetsAndDirectSizeAdjustments() throws {
    _ = NSApplication.shared
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    let bitmap = try XCTUnwrap(RenderPipeline.bitmap(800, 400)?.makeImage())
    let editor = Editor(bitmap, CGRect(x: 0, y: 0, width: 800, height: 400), false)
    editor.palette = StylePalette(prefs)
    editor.selection = CGRect(x: 40, y: 40, width: 600, height: 280)
    editor.cursor = CGPoint(x: 200, y: 200)

    // Non-size tools have nil primaryScrollTarget.
    for tool in [AnnotationTool.move, .redact, .eraser] {
      editor.tool = tool
      XCTAssertNil(editor.primaryScrollTarget, tool.rawValue)
    }

    // Stroke tools map to .width.
    for tool in [
      AnnotationTool.brush, .highlighter, .rectangle, .ellipse, .rounded, .line, .arrow, .polyline,
    ] {
      editor.tool = tool
      XCTAssertEqual(editor.primaryScrollTarget, .width, tool.rawValue)
    }

    // Filled rectangle/ellipse -> nil; filled rounded -> .radius.
    for tool in [AnnotationTool.rectangle, .ellipse] {
      editor.tool = tool
      editor.updateStyle { $0.filled = true }
      XCTAssertNil(editor.primaryScrollTarget, tool.rawValue)
      editor.updateStyle { $0.filled = false }
    }
    editor.tool = .rounded
    editor.updateStyle { $0.filled = true }
    XCTAssertEqual(editor.primaryScrollTarget, .radius)
    editor.adjustStyle(.radius, steps: 2)
    XCTAssertEqual(editor.style.radius, 14)

    // Region highlighter -> nil; standard highlighter -> .width.
    editor.tool = .highlighter
    editor.updateStyle { $0.region = .rectangle }
    XCTAssertNil(editor.primaryScrollTarget)
    editor.updateStyle { $0.region = .standard }
    XCTAssertEqual(editor.primaryScrollTarget, .width)

    // Text/number -> .fontSize (adaptive steps + bounds).
    editor.tool = .text
    XCTAssertEqual(editor.primaryScrollTarget, .fontSize)
    editor.adjustStyle(.fontSize, steps: 1)  // 20 -> 22
    XCTAssertEqual(editor.style.fontSize, 22)
    editor.adjustStyle(.fontSize, steps: -2)  // 22 -> 20 -> 19
    XCTAssertEqual(editor.style.fontSize, 19)
    XCTAssertNotNil(editor.sizeHint)

    // Selected mark updates when scrolling while selected.
    let mark = Annotation(
      tool: .text, points: [CGPoint(x: 100, y: 100)], text: "Hi",
      style: AnnotationStyle(fontSize: 20))
    editor.marks = [mark]
    editor.session.selected = [mark.id]
    editor.adjustStyle(.fontSize, steps: 1)
    XCTAssertEqual(editor.marks[0].style.fontSize, 22)
    editor.session.selected = []

    // Mosaic/blur -> .strength; Loupe -> .magnification.
    editor.tool = .mosaic
    XCTAssertEqual(editor.primaryScrollTarget, .strength)
    editor.adjustStyle(.strength, steps: 1)
    XCTAssertEqual(editor.style.strength, 14)

    editor.tool = .loupe
    XCTAssertEqual(editor.primaryScrollTarget, .magnification)
    editor.adjustStyle(.magnification, steps: 1)
    XCTAssertEqual(editor.style.magnification, 3)

    // Verify drawSizeHint renders cleanly.
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 800, pixelsHigh: 400, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    let gfx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = gfx
    editor.drawSizeHint()
    NSGraphicsContext.restoreGraphicsState()
  }

  @MainActor func testStyleBarCellsExposeCorrectScrollTargets() throws {
    _ = NSApplication.shared
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    let bitmap = try XCTUnwrap(RenderPipeline.bitmap(800, 400)?.makeImage())
    let editor = Editor(bitmap, CGRect(x: 0, y: 0, width: 800, height: 400), false)
    editor.palette = StylePalette(prefs)
    editor.selection = CGRect(x: 40, y: 40, width: 600, height: 280)

    editor.tool = .arrow
    let arrowCells = editor.styleCells()
    XCTAssertEqual(arrowCells[0].scrollTarget, .opacity)  // Color cell
    XCTAssertEqual(arrowCells[1].scrollTarget, .width)
    XCTAssertEqual(arrowCells[2].scrollTarget, .opacity)
    XCTAssertNil(arrowCells[3].scrollTarget)  // Dash
    XCTAssertNil(arrowCells[4].scrollTarget)  // Arrow style

    editor.tool = .text
    let textCells = editor.styleCells()
    XCTAssertEqual(textCells[0].scrollTarget, .opacity)  // Color
    XCTAssertNil(textCells[1].scrollTarget)  // Font
    XCTAssertEqual(textCells[2].scrollTarget, .fontSize)
    XCTAssertNil(textCells[3].scrollTarget)  // B
    XCTAssertNil(textCells[4].scrollTarget)  // I
    XCTAssertEqual(textCells[5].scrollTarget, .opacity)
    XCTAssertNil(textCells[6].scrollTarget)  // Effects

    editor.tool = .mosaic
    let mosaicCells = editor.styleCells()
    XCTAssertNil(mosaicCells[0].scrollTarget)  // Region
    XCTAssertEqual(mosaicCells[1].scrollTarget, .strength)

    editor.tool = .loupe
    let loupeCells = editor.styleCells()
    XCTAssertEqual(loupeCells[0].scrollTarget, .magnification)
  }

  @MainActor func testScrollUpdatesJustDrawnAnnotationLiveAndDetachesOnToolSwitch() throws {
    _ = NSApplication.shared
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    let ctx = try XCTUnwrap(RenderPipeline.bitmap(400, 300))
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
    let bitmap = try XCTUnwrap(ctx.makeImage())
    let editor = Editor(bitmap, CGRect(x: 0, y: 0, width: 400, height: 300), false)
    editor.palette = StylePalette(prefs)
    editor.selection = CGRect(x: 10, y: 10, width: 380, height: 280)

    // 1. Draw and commit a rectangle; session.selected stays empty.
    editor.tool = .rectangle
    editor.draft = Annotation(
      tool: .rectangle,
      points: [CGPoint(x: 60, y: 60), CGPoint(x: 180, y: 180)],
      style: editor.style)
    editor.commit()
    XCTAssertTrue(editor.session.selected.isEmpty)
    XCTAssertEqual(editor.session.lastCommittedID, editor.marks[0].id)
    let beforeData = try XCTUnwrap(editor.rendered()?.dataProvider?.data as Data?)

    // 2. Scroll to widen stroke immediately updates the just-drawn mark and rendered pixels.
    editor.adjustStyle(.width, steps: 6)
    XCTAssertEqual(editor.marks[0].style.width, 9)
    XCTAssertNotNil(editor.sizeHintPreview)
    let afterData = try XCTUnwrap(editor.rendered()?.dataProvider?.data as Data?)
    XCTAssertNotEqual(beforeData, afterData)

    // 3. Draw a mosaic mark and adjust strength directly.
    editor.tool = .mosaic
    editor.draft = Annotation(
      tool: .mosaic,
      points: [CGPoint(x: 200, y: 80), CGPoint(x: 320, y: 200)],
      style: editor.style)
    editor.commit()
    editor.adjustStyle(.strength, steps: 4)
    XCTAssertEqual(editor.marks[1].style.strength, 20)

    // 4. Switching tools detaches lastCommittedID so earlier marks are untouched.
    let rectIdx = try XCTUnwrap(CaptureTool.indexByID["rectangle"])
    editor.performTool(rectIdx)
    XCTAssertNil(editor.session.lastCommittedID)
    editor.adjustStyle(.width, steps: 2)
    XCTAssertEqual(editor.palette.load(.rectangle).width, 11)
    XCTAssertEqual(editor.marks[0].style.width, 9)
  }
}

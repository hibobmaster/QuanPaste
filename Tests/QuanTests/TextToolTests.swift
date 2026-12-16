import AppKit
import SwiftUI
import XCTest

@testable import Quan

final class TextToolTests: XCTestCase {
  func testAnnotationStyleBackwardCompatibleDecodingAndTextDefaults() throws {
    let legacyJSON = """
      {
        "rgb": 16726832,
        "opacity": 0.85,
        "width": 3,
        "filled": false,
        "strength": 12,
        "dash": "solid",
        "arrow": "forward",
        "radius": 10,
        "magnification": 2,
        "fontSize": 24,
        "fontName": "Helvetica",
        "background": true,
        "backgroundRGB": 16777215,
        "outline": 2,
        "outlineRGB": 0,
        "square": false
      }
      """
    let decoded = try JSONDecoder().decode(AnnotationStyle.self, from: Data(legacyJSON.utf8))
    XCTAssertEqual(decoded.fontSize, 24)
    XCTAssertEqual(decoded.fontName, "Helvetica")
    XCTAssertTrue(decoded.background)
    XCTAssertEqual(decoded.outline, 2)
    XCTAssertFalse(decoded.bold)
    XCTAssertFalse(decoded.italic)
    XCTAssertFalse(decoded.textShadow)

    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    let palette = StylePalette(prefs)
    let textDefault = palette.load(.text)
    XCTAssertEqual(textDefault.fontName, "")
    XCTAssertEqual(textDefault.fontSize, 20)
    XCTAssertFalse(textDefault.bold)
    XCTAssertFalse(textDefault.italic)
    XCTAssertTrue(textDefault.textShadow)
    XCTAssertFalse(textDefault.background)
    XCTAssertEqual(textDefault.outline, 0)
  }

  func testSystemFontCatalogSearchResolutionAndRecentFonts() throws {
    let catalog = SystemFontCatalog.shared
    XCTAssertFalse(catalog.families.isEmpty)
    XCTAssertFalse(catalog.families.contains { $0.family.hasPrefix(".") })

    let helvMatches = catalog.search("helvetica")
    XCTAssertTrue(helvMatches.contains { $0.family.localizedCaseInsensitiveContains("Helvetica") })

    let sysRegular = catalog.font(for: AnnotationStyle(fontSize: 18), size: 18)
    let sysBold = catalog.font(for: AnnotationStyle(fontSize: 18, bold: true), size: 18)
    let sysItalic = catalog.font(for: AnnotationStyle(fontSize: 18, italic: true), size: 18)
    XCTAssertEqual(sysRegular.pointSize, 18)
    XCTAssertEqual(sysBold.pointSize, 18)
    XCTAssertEqual(sysItalic.pointSize, 18)
    XCTAssertNotEqual(sysRegular, sysBold)
    XCTAssertNotEqual(sysRegular, sysItalic)

    if catalog.families.contains(where: { $0.family == "PingFang SC" }) {
      let pfRegular = catalog.font(
        for: AnnotationStyle(fontSize: 20, fontName: "PingFang SC"), size: 20)
      let pfBold = catalog.font(
        for: AnnotationStyle(fontSize: 20, fontName: "PingFang SC", bold: true), size: 20)
      let pfItalic = catalog.font(
        for: AnnotationStyle(fontSize: 20, fontName: "PingFang SC", italic: true), size: 20)
      XCTAssertNotEqual(pfRegular.fontName, pfBold.fontName)
      XCTAssertEqual(pfItalic.pointSize, 20, accuracy: 0.01)
      let shear = pfItalic.matrix[2] / max(1, pfItalic.matrix[0])
      XCTAssertEqual(shear, 0.22, accuracy: 0.01)
    }

    // Legacy PostScript name remains resolvable.
    let legacyFont = catalog.font(
      for: AnnotationStyle(fontSize: 16, fontName: "PingFangSC-Regular"), size: 16)
    XCTAssertEqual(legacyFont.pointSize, 16)
    XCTAssertFalse(catalog.displayName(for: "PingFangSC-Regular").isEmpty)

    // Number tool stays bold and ignores italic/fontName.
    let numFont = catalog.font(
      for: AnnotationStyle(fontSize: 18, fontName: "Georgia", bold: false, italic: true),
      size: 18, isNumber: true)
    XCTAssertEqual(numFont, NSFont.boldSystemFont(ofSize: 18))

    // Recent font persistence deduplicates and caps at 6.
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    let palette = StylePalette(prefs)
    palette.rememberFont("")
    for name in ["A", "B", "C", "D", "E", "F", "G"] { palette.rememberFont(name) }
    palette.rememberFont("C")
    XCTAssertEqual(palette.recentFonts, ["C", "G", "F", "E", "D", "B"])
  }

  func testMultilineLayoutBackgroundOutlineShadowAndNumberIsolation() throws {
    let style = AnnotationStyle(rgb: 0xFF0000, fontSize: 20)
    let single = TextLayout.textSize(of: "Line 1", style: style, scale: 1)
    let multi = TextLayout.textSize(of: "Line 1\nLine 2\nLine 3", style: style, scale: 1)
    let trailingNewline = TextLayout.textSize(of: "Line 1\n", style: style, scale: 1)
    XCTAssertGreaterThan(multi.height, single.height * 2.5)
    XCTAssertGreaterThan(trailingNewline.height, single.height * 1.5)

    let origin = CGPoint(x: 40, y: 40)
    let plainMark = Annotation(tool: .text, points: [origin], text: "Hello\nWorld", style: style)
    var bgStyle = style
    bgStyle.background = true
    bgStyle.backgroundRGB = 0xFFFFFF
    let bgMark = Annotation(tool: .text, points: [origin], text: "Hello\nWorld", style: bgStyle)
    XCTAssertTrue(bgMark.bounds(1).contains(plainMark.bounds(1)))
    XCTAssertGreaterThan(bgMark.bounds(1).width, plainMark.bounds(1).width)

    let bg = try XCTUnwrap(RenderPipeline.bitmap(240, 140))
    bg.setFillColor(NSColor.lightGray.cgColor)
    bg.fill(CGRect(x: 0, y: 0, width: 240, height: 140))
    let source = try XCTUnwrap(bg.makeImage())
    let renderer = RenderPipeline()

    // Background + outline + shadow + opacity < 1 renders cleanly.
    var styled = AnnotationStyle(
      rgb: 0xFF3B30, opacity: 0.7, fontSize: 24, bold: true, textShadow: true,
      background: true, backgroundRGB: 0x112233, outline: 3, outlineRGB: 0xFFFFFF)
    let styledMark = Annotation(
      tool: .text, points: [CGPoint(x: 30, y: 30)], text: "Alpha\nBeta", style: styled)
    let rendered = try XCTUnwrap(
      renderer.render(
        ImageDocument(source: source, annotations: [styledMark]), region: source.pixelBounds))
    let cornerPixel = try XCTUnwrap(NSBitmapImageRep(cgImage: rendered).colorAt(x: 26, y: 95))
    XCTAssertGreaterThan(cornerPixel.blueComponent, cornerPixel.redComponent)

    // Number badge ignores textShadow/background/outline.
    styled.square = false
    let numMark = Annotation(
      tool: .number, points: [CGPoint(x: 120, y: 70)], text: "1", style: styled)
    let numRendered = try XCTUnwrap(
      renderer.render(
        ImageDocument(source: source, annotations: [numMark]), region: source.pixelBounds))
    // Background outside the badge circle remains lightGray.
    let outsideBadge = try XCTUnwrap(
      NSBitmapImageRep(cgImage: numRendered).colorAt(x: 5, y: 5)?.usingColorSpace(.sRGB))
    XCTAssertEqual(outsideBadge.redComponent, outsideBadge.blueComponent, accuracy: 0.02)
  }

  @MainActor func testInlineTextLifecycleShortcutsSwitchingAndZoomedCanvas() throws {
    _ = NSApplication.shared
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    func mouse(_ type: NSEvent.EventType, at p: CGPoint, clicks: Int = 1) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: type, location: p, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: 0, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
    }
    func key(_ code: UInt16, flags: NSEvent.ModifierFlags = [], chars: String = "") throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
          context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false,
          keyCode: code))
    }

    let bitmap = try XCTUnwrap(RenderPipeline.bitmap(800, 600)?.makeImage())
    let editor = Editor(bitmap, CGRect(x: 0, y: 0, width: 800, height: 600), false)
    editor.palette = StylePalette(prefs)
    editor.selection = CGRect(x: 20, y: 20, width: 760, height: 560)
    editor.tool = .text

    // 1. Clicking canvas opens inline editor without modal alert.
    editor.mouseDown(with: try mouse(.leftMouseDown, at: CGPoint(x: 120, y: 300)))
    let inline1 = try XCTUnwrap(editor.inlineText)
    XCTAssertTrue(inline1.overlay.superview === editor)

    // 2. Typing, Enter newline, selecting all, ⌘B, ⌘I, ⌘+, and live Style Bar updates keep editor open.
    inline1.overlay.textView.insertText("Hello", replacementRange: NSRange(location: 0, length: 0))
    inline1.overlay.textView.keyDown(with: try key(36))  // Enter -> newline
    inline1.overlay.textView.insertText("World", replacementRange: NSRange(location: 6, length: 0))
    inline1.overlay.textView.setSelectedRange(NSRange(location: 0, length: 11))
    inline1.overlay.textView.keyDown(with: try key(11, flags: .command))  // ⌘B
    inline1.overlay.textView.keyDown(with: try key(34, flags: .command))  // ⌘I
    inline1.overlay.textView.keyDown(with: try key(24, flags: .command))  // ⌘+
    editor.updateStyle {
      $0.background = true
      $0.outline = 2
    }
    XCTAssertNotNil(editor.inlineText)
    XCTAssertEqual(inline1.overlay.activeTraits().bold, true)
    XCTAssertEqual(inline1.overlay.activeTraits().italic, true)
    XCTAssertEqual(editor.style.fontSize, 22)
    XCTAssertTrue(editor.style.background)
    XCTAssertEqual(editor.style.outline, 2)

    // 3. Dragging inline border moves anchor without committing.
    let beforeAnchor = try XCTUnwrap(editor.inlineText?.anchorTopLeft)
    editor.moveInlineText(byViewDelta: CGPoint(x: 25, y: -15))
    let afterAnchor = try XCTUnwrap(editor.inlineText?.anchorTopLeft)
    XCTAssertEqual(afterAnchor.x, beforeAnchor.x + 25, accuracy: 0.5)
    XCTAssertEqual(afterAnchor.y, beforeAnchor.y - 15, accuracy: 0.5)

    // 4. ⌘+Enter commits multiline text cleanly.
    inline1.overlay.textView.keyDown(with: try key(36, flags: .command))
    XCTAssertNil(editor.inlineText)
    XCTAssertEqual(editor.marks.count, 1)
    XCTAssertEqual(editor.marks[0].text, "Hello\nWorld")
    XCTAssertTrue(editor.marks[0].style.bold)

    // 5. Clicking blank canvas while typing empty text discards cleanly and doesn't open another box.
    editor.mouseDown(with: try mouse(.leftMouseDown, at: CGPoint(x: 420, y: 420)))
    XCTAssertNotNil(editor.inlineText)
    editor.mouseDown(with: try mouse(.leftMouseDown, at: CGPoint(x: 520, y: 420)))
    XCTAssertNil(editor.inlineText)
    XCTAssertEqual(editor.marks.count, 1)

    // 6. Esc commits non-empty text and keeps editor alive (never closes).
    editor.mouseDown(with: try mouse(.leftMouseDown, at: CGPoint(x: 420, y: 200)))
    editor.inlineText?.overlay.textView.insertText(
      "Second", replacementRange: NSRange(location: 0, length: 0))
    editor.inlineText?.overlay.textView.keyDown(with: try key(53))
    XCTAssertNil(editor.inlineText)
    XCTAssertEqual(editor.marks.count, 2)

    // 7. Clicking an existing text mark in .text mode switches to editing it & hides duplicate mark.
    let secondCenter = editor.marks[1].bounds(1).center
    editor.mouseDown(with: try mouse(.leftMouseDown, at: secondCenter))
    XCTAssertEqual(editor.inlineText?.editingID, editor.marks[1].id)
    XCTAssertEqual(editor.session.hiddenID, editor.marks[1].id)

    // Clearing text to empty removes the edited mark upon commit.
    editor.inlineText?.overlay.textView.string = ""
    editor.commitInlineText()
    XCTAssertNil(editor.session.hiddenID)
    XCTAssertEqual(editor.marks.count, 1)

    // 8. Double-clicking a rotated text mark in .move mode edits inline and preserves angle.
    editor.marks[0].angle = 0.25
    editor.tool = .move
    let firstCenter = editor.marks[0].bounds(1).center
    editor.mouseDown(with: try mouse(.leftMouseDown, at: firstCenter, clicks: 2))
    XCTAssertEqual(editor.inlineText?.editingID, editor.marks[0].id)
    editor.inlineText?.overlay.textView.string = "Updated"
    let rectIdx = try XCTUnwrap(CaptureTool.indexByID["rectangle"])
    editor.performTool(rectIdx)  // Switching tools auto-commits inline text.
    XCTAssertNil(editor.inlineText)
    XCTAssertEqual(editor.marks[0].text, "Updated")
    XCTAssertEqual(editor.marks[0].angle, 0.25, accuracy: 0.001)

    // 9. Zoomed/scrolled Canvas mode maps clicks and committed coordinates accurately.
    let tallImage = try XCTUnwrap(RenderPipeline.bitmap(1200, 2400)?.makeImage())
    let doc = ImageDocument(source: tallImage, scale: 2)
    let canvasEditor = Editor(tallImage, CGRect(x: 0, y: 0, width: 800, height: 600), false, document: doc)
    canvasEditor.palette = StylePalette(prefs)
    canvasEditor.tool = .text
    var canvas = try XCTUnwrap(canvasEditor.canvas)
    canvas.zoom(by: 2.0, at: canvas.viewport.center)
    canvasEditor.canvas = canvas
    let clickView = CGPoint(x: canvas.viewport.midX, y: canvas.viewport.midY)
    let expectedImgPt = canvasEditor.point(try mouse(.leftMouseDown, at: clickView))
    canvasEditor.mouseDown(with: try mouse(.leftMouseDown, at: clickView))
    let zoomedInline = try XCTUnwrap(canvasEditor.inlineText)
    zoomedInline.overlay.textView.insertText("Zoom", replacementRange: NSRange(location: 0, length: 0))
    canvasEditor.commitInlineText()
    XCTAssertEqual(canvasEditor.marks.count, 1)
    XCTAssertEqual(canvasEditor.marks[0].first.x, expectedImgPt.x, accuracy: 2.0)

    // 10. Popovers instantiate cleanly without layout errors.
    let fontPopover = NSHostingController(
      rootView: StyleFontPickerView(selectedFontName: "", recentFonts: ["Helvetica"], onSelect: { _ in }))
    fontPopover.view.layoutSubtreeIfNeeded()
    XCTAssertGreaterThan(fontPopover.view.fittingSize.height, 200)

    let effectsPopover = NSHostingController(
      rootView: StyleTextEffectsView(
        initialStyle: AnnotationStyle(textShadow: true, background: true, outline: 2),
        recentColors: [0xFF3B30],
        onUpdate: { _ in },
        onRememberColor: { _ in },
        onOpenSystemPanel: { _, _ in }))
    effectsPopover.view.layoutSubtreeIfNeeded()
    XCTAssertGreaterThan(effectsPopover.view.fittingSize.height, 120)
  }

  @MainActor func testPartialBoldItalicSelectionCaretFontPreservationAndPersistence() throws {
    _ = NSApplication.shared
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    func mouse(_ type: NSEvent.EventType, at p: CGPoint, clicks: Int = 1) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: type, location: p, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: 0, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
    }
    func key(_ code: UInt16, flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
          context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
          keyCode: code))
    }

    let bg = try XCTUnwrap(RenderPipeline.bitmap(600, 400))
    bg.setFillColor(NSColor.white.cgColor)
    bg.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
    let bitmap = try XCTUnwrap(bg.makeImage())
    let editor = Editor(bitmap, CGRect(x: 0, y: 0, width: 600, height: 400), false)
    editor.palette = StylePalette(prefs)
    editor.selection = CGRect(x: 10, y: 10, width: 580, height: 380)
    editor.tool = .text

    // 1. Selecting a substring and toggling B / I only affects that substring and preserves selection.
    editor.mouseDown(with: try mouse(.leftMouseDown, at: CGPoint(x: 80, y: 200)))
    let inline1 = try XCTUnwrap(editor.inlineText)
    inline1.overlay.textView.insertText("Hello World", replacementRange: NSRange(location: 0, length: 0))
    inline1.overlay.textView.setSelectedRange(NSRange(location: 6, length: 5))  // "World"
    editor.toggleTextTrait(.bold)
    editor.toggleTextTrait(.italic)
    XCTAssertEqual(inline1.overlay.textView.selectedRange(), NSRange(location: 6, length: 5))
    XCTAssertTrue(inline1.overlay.activeTraits().bold)
    XCTAssertTrue(inline1.overlay.activeTraits().italic)
    let livePlainFont = try XCTUnwrap(
      inline1.overlay.textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
    let liveStyledFont = try XCTUnwrap(
      inline1.overlay.textView.textStorage?.attribute(.font, at: 6, effectiveRange: nil) as? NSFont)
    XCTAssertNotEqual(livePlainFont, liveStyledFont)

    // Style Bar B/I cells reflect the active range.
    let cellsDuringBoldSelection = editor.styleCells()
    XCTAssertTrue(cellsDuringBoldSelection[3].isActive)
    XCTAssertTrue(cellsDuringBoldSelection[4].isActive)

    // Moving selection to "Hello " reflects non-bold/non-italic in Style Bar.
    inline1.overlay.textView.setSelectedRange(NSRange(location: 0, length: 5))
    XCTAssertFalse(inline1.overlay.activeTraits().bold)
    XCTAssertFalse(inline1.overlay.activeTraits().italic)
    let cellsDuringPlainSelection = editor.styleCells()
    XCTAssertFalse(cellsDuringPlainSelection[3].isActive)
    XCTAssertFalse(cellsDuringPlainSelection[4].isActive)

    // Changing font family & font size keeps per-range bold/italic intact.
    editor.updateStyle {
      $0.fontName = "Helvetica"
      $0.fontSize = 28
    }
    let updatedPlainFont = try XCTUnwrap(
      inline1.overlay.textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
    let updatedStyledFont = try XCTUnwrap(
      inline1.overlay.textView.textStorage?.attribute(.font, at: 6, effectiveRange: nil) as? NSFont)
    XCTAssertEqual(updatedPlainFont.pointSize, 28, accuracy: 0.01)
    XCTAssertNotEqual(updatedPlainFont, updatedStyledFont)
    editor.commitInlineText()
    XCTAssertEqual(editor.marks.count, 1)
    XCTAssertEqual(
      editor.marks[0].textRuns,
      [
        TextStyleRun(location: 0, length: 6, bold: false, italic: false),
        TextStyleRun(location: 6, length: 5, bold: true, italic: true),
      ])
    XCTAssertFalse(editor.marks[0].style.bold)
    XCTAssertEqual(editor.marks[0].style.fontName, "Helvetica")
    XCTAssertEqual(editor.marks[0].style.fontSize, 28)

    // 2. Codable round-trip preserves textRuns; legacy JSON without textRuns decodes cleanly.
    let encoded = try JSONEncoder().encode(editor.marks[0])
    let decoded = try JSONDecoder().decode(Annotation.self, from: encoded)
    XCTAssertEqual(decoded.textRuns, editor.marks[0].textRuns)

    // 3. Re-editing committed mixed-run mark preserves runs and allows editing.
    editor.beginInlineText(editing: editor.marks[0])
    let inlineReedit = try XCTUnwrap(editor.inlineText)
    XCTAssertEqual(inlineReedit.overlay.extractRuns().runs, editor.marks[0].textRuns)
    let reeditPlainFont = try XCTUnwrap(
      inlineReedit.overlay.textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
    let reeditStyledFont = try XCTUnwrap(
      inlineReedit.overlay.textView.textStorage?.attribute(.font, at: 6, effectiveRange: nil) as? NSFont)
    XCTAssertNotEqual(reeditPlainFont, reeditStyledFont)
    editor.commitInlineText()
    XCTAssertEqual(editor.marks[0].textRuns?.count, 2)

    // 4. Caret-only toggle mid-typing creates distinct runs for subsequent text.
    editor.mouseDown(with: try mouse(.leftMouseDown, at: CGPoint(x: 80, y: 120)))
    let inline2 = try XCTUnwrap(editor.inlineText)
    inline2.overlay.textView.insertText("Normal ", replacementRange: NSRange(location: 0, length: 0))
    inline2.overlay.textView.keyDown(with: try key(11, flags: .command))  // ⌘B on caret
    inline2.overlay.textView.insertText("Bold", replacementRange: NSRange(location: 7, length: 0))
    inline2.overlay.textView.keyDown(with: try key(11, flags: .command))  // ⌘B off
    inline2.overlay.textView.insertText(" End", replacementRange: NSRange(location: 11, length: 0))
    editor.commitInlineText()
    XCTAssertEqual(editor.marks.count, 2)
    XCTAssertEqual(
      editor.marks[1].textRuns,
      [
        TextStyleRun(location: 0, length: 7, bold: false, italic: false),
        TextStyleRun(location: 7, length: 4, bold: true, italic: false),
        TextStyleRun(location: 11, length: 4, bold: false, italic: false),
      ])

    // 5. Move-mode whole-mark B toggle updates all runs' bold while preserving per-run italic.
    editor.tool = .move
    editor.session.selected = [editor.marks[0].id]
    editor.toggleTextTrait(.bold)
    XCTAssertEqual(
      editor.marks[0].textRuns,
      [
        TextStyleRun(location: 0, length: 6, bold: true, italic: false),
        TextStyleRun(location: 6, length: 5, bold: true, italic: true),
      ])

    // 6. Empty editor toggle updates default style.
    editor.palette.save(AnnotationStyle(rgb: 0xFF3B30, textShadow: true), for: .text)
    editor.tool = .text
    editor.session.selected = []
    editor.mouseDown(with: try mouse(.leftMouseDown, at: CGPoint(x: 300, y: 250)))
    let inline3 = try XCTUnwrap(editor.inlineText)
    XCTAssertFalse(editor.style.bold)
    editor.toggleTextTrait(.bold)
    XCTAssertTrue(editor.style.bold)
    inline3.overlay.textView.insertText("AllBold", replacementRange: NSRange(location: 0, length: 0))
    editor.commitInlineText()
    XCTAssertNil(editor.marks[2].textRuns)
    XCTAssertTrue(editor.marks[2].style.bold)
    editor.palette.save(AnnotationStyle(rgb: 0xFF3B30, textShadow: true), for: .text)

    // 7. Mixed-run rendering differs visually from plain rendering.
    let plain = Annotation(
      tool: .text, points: [CGPoint(x: 40, y: 40)], text: "Hello World",
      style: AnnotationStyle(rgb: 0x000000, fontSize: 28))
    var mixed = plain
    mixed.textRuns = [
      TextStyleRun(location: 0, length: 6, bold: false, italic: false),
      TextStyleRun(location: 6, length: 5, bold: true, italic: true),
    ]
    let imgPlain = try XCTUnwrap(
      RenderPipeline().render(ImageDocument(source: bitmap, annotations: [plain]), region: bitmap.pixelBounds))
    let imgMixed = try XCTUnwrap(
      RenderPipeline().render(ImageDocument(source: bitmap, annotations: [mixed]), region: bitmap.pixelBounds))
    XCTAssertNotEqual(imgPlain.dataProvider?.data as Data?, imgMixed.dataProvider?.data as Data?)
  }

  @MainActor func testInlineEditingAndCommittedRenderingMatchPixelBoundsAt2xRetina() throws {
    _ = NSApplication.shared
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    func pixelBox(of image: CGImage) -> (minX: Int, maxX: Int, minY: Int, maxY: Int) {
      let rep = NSBitmapImageRep(cgImage: image)
      var minX = Int.max
      var maxX = -1
      var minY = Int.max
      var maxY = -1
      for y in 0..<image.height {
        for x in 0..<image.width {
          if (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 {
            minX = min(minX, x)
            maxX = max(maxX, x)
            minY = min(minY, y)
            maxY = max(maxY, y)
          }
        }
      }
      return (minX, maxX, minY, maxY)
    }

    for sample in ["测试中文", "Hello 世界 123", "第一行 Hello\n第二行 World"] {
      let blank = try XCTUnwrap(RenderPipeline.bitmap(600, 320)?.makeImage())
      let editor = Editor(blank, CGRect(x: 0, y: 0, width: 300, height: 160), false)
      editor.palette = StylePalette(prefs)
      editor.palette.save(
        AnnotationStyle(rgb: 0xFF3B30, fontSize: 20, textShadow: false), for: .text)
      editor.selection = editor.full
      editor.tool = .text

      editor.beginInlineText(at: CGPoint(x: 80, y: 200))
      let active = try XCTUnwrap(editor.inlineText)
      active.overlay.textView.insertText(sample, replacementRange: NSRange(location: 0, length: 0))

      // Render live inline overlay at 2x backing scale (suppressing border stroke check via textView alone).
      let liveCtx = try XCTUnwrap(RenderPipeline.bitmap(600, 320))
      liveCtx.scaleBy(x: 2, y: 2)
      let liveGfx = NSGraphicsContext(cgContext: liveCtx, flipped: false)
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = liveGfx
      active.overlay.textView.frame = CGRect(
        x: active.overlay.frame.minX + active.overlay.textView.frame.minX,
        y: active.overlay.frame.minY + active.overlay.textView.frame.minY,
        width: active.overlay.textView.frame.width,
        height: active.overlay.textView.frame.height)
      let host = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 160))
      host.addSubview(active.overlay.textView)
      host.displayIgnoringOpacity(host.bounds, in: liveGfx)
      NSGraphicsContext.restoreGraphicsState()
      let liveBox = pixelBox(of: try XCTUnwrap(liveCtx.makeImage()))

      // Reattach textView before committing so commitInlineText cleans up normally.
      active.overlay.addSubview(active.overlay.textView)
      editor.commitInlineText()
      let committedImg = try XCTUnwrap(editor.rendered())
      let committedBox = pixelBox(of: committedImg)

      XCTAssertLessThanOrEqual(abs(liveBox.minX - committedBox.minX), 1, sample)
      XCTAssertLessThanOrEqual(abs(liveBox.maxX - committedBox.maxX), 1, sample)
      XCTAssertLessThanOrEqual(abs(liveBox.minY - committedBox.minY), 1, sample)
      XCTAssertLessThanOrEqual(abs(liveBox.maxY - committedBox.maxY), 1, sample)
    }
  }
}

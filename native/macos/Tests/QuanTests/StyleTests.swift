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
      XCTAssertEqual(editor.styleLayout().last?.0.title, "…")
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
      XCTAssertEqual(colorCells.first?.rgb, editor.style.rgb, tool.rawValue)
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
}

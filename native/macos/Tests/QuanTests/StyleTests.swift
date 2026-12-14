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
}

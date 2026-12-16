import QuanVerification
import SwiftUI
import XCTest

@testable import Quan

/// Render only the synthetic host view. Never capture the screen or other windows.
@MainActor func checkViewSnapshot(_ view: NSView, _ name: String) throws {
  let languages = ProcessInfo.processInfo.environment
  if let expected = languages["QUANPASTE_EXPECT_LANGUAGE"] {
    XCTAssertEqual(currentLanguage.rawValue, expected)
  }
  guard let folder = languages["QUANPASTE_TEST_SNAPSHOTS"] else { return }
  let dir = URL(fileURLWithPath: folder)
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
  view.cacheDisplay(in: view.bounds, to: rep)
  let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
  let file = dir.appendingPathComponent(currentLanguage.rawValue + "-" + name + ".png")
  try data.write(to: file, options: .atomic)
}

final class VisualTests: XCTestCase {
  @MainActor func testNarrowEditorAndPreferenceSheets() async throws {
    _ = NSApplication.shared
    let frame = CGRect(x: 10, y: 60, width: 800, height: 560)
    let window = NSWindow(contentRect: frame, styleMask: .titled, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let source = try VerificationPage(width: 1400, height: 900, density: 2).bitmap
    let doc = ImageDocument(
      source: source, scale: 2,
      annotations: [
        Annotation(tool: .redact, points: [CGPoint(x: 100, y: 598), CGPoint(x: 530, y: 675)]),
        Annotation(tool: .arrow, points: [CGPoint(x: 980, y: 430), CGPoint(x: 655, y: 558)]),
      ])
    let e = Editor(source, frame, false, document: doc)
    e.tool = .text
    window.contentView = e
    window.orderBack(nil)
    try await Task.sleep(for: .milliseconds(100))
    XCTAssertTrue(e.barVisible)
    XCTAssertTrue(e.toolbarIndices.contains(-1))
    XCTAssertTrue(e.styleLayout().allSatisfy { e.bounds.contains($0.1) })
    let canvas = try XCTUnwrap(e.canvas)
    XCTAssertTrue(e.bounds.contains(canvas.header))
    XCTAssertGreaterThanOrEqual(canvas.header.height, 24)
    XCTAssertGreaterThanOrEqual(canvas.header.minY, canvas.viewport.maxY)
    XCTAssertLessThanOrEqual(e.bar.maxY, canvas.viewport.minY)
    try checkViewSnapshot(e, "canvas")
    for tool in [AnnotationTool.highlighter, .mosaic, .blur, .eraser, .arrow] {
      e.tool = tool
      let cells = e.styleLayout()
      XCTAssertFalse(cells.isEmpty)
      XCTAssertTrue(cells.allSatisfy { e.bounds.contains($0.1) })
      if tool != .arrow {
        let options = NSMenu()
        cells.first { $0.0.rgb == nil }?.0.run(options)
        XCTAssertEqual(options.items.count, tool.regions.count)
      }
    }
    let defaults = AppEnvironment.current.preferences
    let recipe = CaptureRecipe(name: "Region", source: .sized, command: "editor.copy")
    let row = ShortcutRow(
      id: "capture", index: 0, name: ShortcutAction.capture.name, icon: "viewfinder")
    for (name, view) in [
      ("recipe", AnyView(RecipeForm(recipe: recipe, save: { _ in }))),
      ("rules", AnyView(ShortcutRuleForm(row: row, rules: "Example.app", save: { _ in }))),
      (
        "gesture",
        AnyView(
          VStack(spacing: 12) { SuperCaptureOptions() }.padding().frame(width: 460, height: 270))
      ),
      ("inputs", AnyView(InputOptions())), ("integration", AnyView(IntegrationSettings())),
      (
        "redaction-rules",
        AnyView(RedactionRulesSheet(initialSelection: SensitiveCategory.defaultEnabledSet))
      ),
      (
        "toolbar-settings",
        AnyView(ToolbarSettingsSheet(prefs: defaults, initialConfig: .default))
      ),
      (
        "third-party-notices",
        AnyView(
          AboutDocumentSheet(
            document: .thirdParty,
            licenseText: "MIT",
            webpLicenseText: "Copyright (c) 2010, Google Inc."
          ))
      ),
    ] {
      for dark in [false, true] {
        let host = NSHostingView(
          rootView: view.background(Color(nsColor: .windowBackgroundColor)).defaultAppStorage(
            defaults))
        window.contentView = host
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let ideal = host.intrinsicContentSize
        window.setContentSize(ideal)
        try await Task.sleep(for: .milliseconds(90))
        host.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(host.frame.width, 520)
        XCTAssertLessThanOrEqual(host.frame.height, 600)
        XCTAssertGreaterThan(host.frame.height, 200)
        try checkViewSnapshot(host, name + (dark ? "-dark" : "-light"))
      }
    }
  }
}

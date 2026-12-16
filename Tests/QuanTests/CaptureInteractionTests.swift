import AppKit
import XCTest

@testable import Quan

final class CaptureInteractionTests: XCTestCase {
  private func editor() -> Editor {
    _ = NSApplication.shared
    let c = CGContext(
      data: nil, width: 1400, height: 800, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor.white)
    c.fill(CGRect(x: 0, y: 0, width: 1400, height: 800))
    c.setFillColor(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).cgColor)
    c.fill(CGRect(x: 0, y: 799, width: 1, height: 1))
    let e = Editor(c.makeImage()!, CGRect(x: -700, y: 0, width: 700, height: 400), false)
    e.selection = CGRect(x: 100, y: 100, width: 1100, height: 500)
    e.cursor = CGPoint(x: 200, y: 250)
    return e
  }

  private func key(
    _ code: UInt16, _ flags: NSEvent.ModifierFlags = [], _ type: NSEvent.EventType = .keyDown
  ) -> NSEvent {
    NSEvent.keyEvent(
      with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
      context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code
    )!
  }

  func testCompositeColorAndCopy() {
    onMain {
      let e = editor()
      let pb = NSPasteboard.withUniqueName()
      defer { pb.releaseGlobally() }
      let selection = e.selection
      e.copyColor(to: pb)
      XCTAssertEqual(pb.string(forType: .string), "#FFFFFF")
      e.draft = Annotation(
        tool: .redact, points: [CGPoint(x: 180, y: 220), CGPoint(x: 220, y: 280)])
      e.commit()
      XCTAssertTrue(e.rendered()! === e.rendered()!)
      e.copyColor(to: pb)
      XCTAssertEqual(pb.string(forType: .string), "#000000")
      XCTAssertEqual(e.selection, selection)
      e.flagsChanged(with: self.key(56, .shift, .flagsChanged))
      e.flagsChanged(with: self.key(56, [], .flagsChanged))
      e.copyColor(to: pb)
      XCTAssertEqual(pb.string(forType: .string), "rgb(0, 0, 0)")
      e.flagsChanged(with: self.key(60, .shift, .flagsChanged))
      e.keyDown(with: self.key(124, .shift))
      e.flagsChanged(with: self.key(60, [], .flagsChanged))
      XCTAssertTrue(e.colorMode.rgb)
      XCTAssertEqual(e.selection?.minX, 110)
      e.initial = e.selection
      e.flagsChanged(with: self.key(56, .shift, .flagsChanged))
      e.flagsChanged(with: self.key(56, [], .flagsChanged))
      e.initial = nil
      XCTAssertTrue(e.colorMode.rgb)
      e.back(false)
      XCTAssertEqual(e.pixel(e.rendered()!), 0xffffff)
      e.back(true)
      XCTAssertEqual(e.pixel(e.rendered()!), 0)
      e.cursor = CGPoint(x: 0, y: 800)
      XCTAssertEqual(e.pixel(e.rendered()!), 0xff0000)
      e.cursor = CGPoint(x: 1400, y: 0)
      XCTAssertEqual(e.sample.origin, CGPoint(x: 1399, y: 799))
    }
  }

  @MainActor func testColorKeyboardConfirmationOnlyReturnsText() throws {
    let picker = Editor(editor().image, CGRect(x: 0, y: 0, width: 700, height: 400), true)
    picker.cursor = CGPoint(x: 50, y: 50)
    let count = actionPasteboard.changeCount
    defer { app.end() }
    for (code, flags) in [(UInt16(36), NSEvent.ModifierFlags()), (76, []), (8, .command)] {
      var reply: CommandReply?
      app.interactive = InteractiveRequest(CommandRequest(verb: .color, format: "rgb")) {
        reply = $0
      }
      picker.keyDown(with: key(1, .command))
      XCTAssertNil(reply)
      picker.keyDown(with: key(code, flags))
      XCTAssertEqual(reply?.value, "rgb(255, 255, 255)")
      XCTAssertNil(app.interactive)
      XCTAssertEqual(actionPasteboard.changeCount, count)
    }
  }
  @MainActor func testRecognizeSelectionIsCancellableAndDoesNotExport() async {
    let e = editor()
    let count = actionPasteboard.changeCount
    var replies: [CommandReply] = []
    app.interactive = InteractiveRequest(CommandRequest(verb: .ocr)) { replies.append($0) }
    app.afterSelection = .ocr
    defer { app.end() }
    e.keyDown(with: key(36))
    let task = app.ocrTask
    XCTAssertNotNil(task)
    e.keyDown(with: key(53))
    await task?.value
    XCTAssertTrue(task?.isCancelled == true)
    XCTAssertEqual(replies.map(\.code), [CommandFailure.cancelled.rawValue])
    XCTAssertEqual(actionPasteboard.changeCount, count)
    XCTAssertFalse(app.busy)
  }
  func testToolbarMappings() {
    onMain {
      let e = editor()
      e.toolbarConfig = .default
      XCTAssertTrue(e.toolbarIndices.contains(-1))
      XCTAssertEqual(e.toolbarIndices.count, ToolbarConfig.defaultPinnedIDs.count + 1)
      let copyIdx = CaptureTool.indexByID["copy"]!
      let cancelIdx = CaptureTool.indexByID["cancel"]!
      XCTAssertEqual(Array(e.toolbarIndices.suffix(2)), [copyIdx, cancelIdx])
      for index in e.toolbarIndices {
        let rect = e.slotRect(for: index)!
        XCTAssertEqual(e.button(at: CGPoint(x: rect.midX, y: rect.midY)), index)
      }

      // Narrow width overflows left sections into ••• while preserving copy and cancel.
      e.setFrameSize(NSSize(width: 320, height: 800))
      XCTAssertTrue(e.toolbarIndices.contains(-1))
      XCTAssertLessThan(e.toolbarIndices.count, ToolbarConfig.defaultPinnedIDs.count + 1)
      XCTAssertEqual(Array(e.toolbarIndices.suffix(2)), [copyIdx, cancelIdx])

      // Wide frame with all tools pinned hides ••• and maps every tool slot.
      e.setFrameSize(NSSize(width: 1280, height: 800))
      e.toolbarConfig = .allPinned
      XCTAssertFalse(e.toolbarIndices.contains(-1))
      XCTAssertEqual(e.toolbarIndices.count, CaptureTool.all.count)
      XCTAssertEqual(Set(e.toolbarIndices), Set(CaptureTool.all.indices))
      XCTAssertEqual(Set(CaptureTool.all.compactMap(\.tool)), Set(AnnotationTool.allCases))
      for index in e.toolbarIndices {
        let rect = e.slotRect(for: index)!
        XCTAssertEqual(e.button(at: CGPoint(x: rect.midX, y: rect.midY)), index)
      }

      // Reset to default and verify all 29 shortcuts work (both pinned and folded).
      e.toolbarConfig = .default
      for (i, item) in CaptureTool.all.enumerated() {
        XCTAssertNotNil(
          NSImage(systemSymbolName: item.icon, accessibilityDescription: nil), item.icon)
        XCTAssertTrue(item.hint.contains(item.key))
        XCTAssertEqual(CaptureTool.index(item.code, item.flags), i)
        if let tool = item.tool {
          e.keyDown(with: self.key(item.code))
          XCTAssertEqual(e.tool, tool)
        }
      }
      XCTAssertNil(CaptureTool.index(8, []))
      XCTAssertNil(CaptureTool.index(35, .option))
    }
  }

  func testPinPositionAndClose() {
    onMain {
      _ = NSApplication.shared
      let count = app.pins.count
      let origin = CGPoint(x: 100, y: 120)
      let image = NSImage(size: CGSize(width: 150, height: 90))
      app.pin(image, at: origin)
      let p = app.pins.last!
      let pin = p.contentView as! Pin
      defer { pin.closePin() }
      XCTAssertEqual(p.frame.origin, origin)
      XCTAssertEqual(p.frame.size, image.size)
      XCTAssertEqual(p.level, .floating)
      XCTAssertTrue(p.firstResponder === pin)
      let controls = pin.subviews.compactMap { $0 as? NSStackView }.first!
      XCTAssertTrue(controls.isHidden)
      pin.mouseEntered(with: self.key(0))
      pin.layoutSubtreeIfNeeded()
      XCTAssertFalse(controls.isHidden)
      XCTAssertEqual(controls.arrangedSubviews.count, 2)
      XCTAssertTrue(pin.bounds.contains(controls.frame))
      pin.mouseExited(with: self.key(0))
      XCTAssertTrue(controls.isHidden)
      pin.keyDown(with: self.key(13, .command))
      XCTAssertNil(p.contentView)
      XCTAssertEqual(app.pins.count, count)
    }
  }

  func testExportRemembersOnlySuccessfulFolder() async throws {
    let suite = UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    let target = root.appendingPathComponent("选择的位置")
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
    defer {
      try? FileManager.default.removeItem(at: root)
      prefs.removePersistentDomain(forName: suite)
    }
    let store = Store(root)
    let image = CGContext(
      data: nil, width: 32, height: 24, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      .makeImage()!
    var config = Export(directory: root)
    XCTAssertEqual(config.startingDirectory(prefs).path, root.path)
    for format in ["PNG", "JPEG", "WEBP"] {
      config.format = format
      let file = target.appendingPathComponent("自定义文件名." + config.fileExtension)
      try await store.export(image, config, to: file, prefs: prefs)
      XCTAssertEqual(try Codec.read(file).width, 32)
      XCTAssertEqual(config.startingDirectory(prefs).path, target.path)
    }
    do {
      try await store.export(
        image, config, to: root.appendingPathComponent("missing/test.webp"), prefs: prefs)
      XCTFail("Missing folder should fail")
    } catch {}
    XCTAssertEqual(config.startingDirectory(prefs).path, target.path)
    try FileManager.default.removeItem(at: target)
    XCTAssertEqual(config.startingDirectory(prefs).path, root.path)
  }

  func testLensWidthAndHintsStayFixed() {
    onMain {
      let e = editor()
      e.selection = nil
      let event = NSEvent.mouseEvent(
        with: .mouseMoved, location: CGPoint(x: 200, y: 300), modifierFlags: [],
        timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
      e.mouseMoved(with: event)
      for rgb in [false, true] {
        e.colorMode.rgb = rgb
        let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: 700, pixelsHigh: 400, bitsPerSample: 8,
          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
          bytesPerRow: 0, bitsPerPixel: 0)!
        let graphics = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        e.drawColor(e.image, graphics.cgContext)
        NSGraphicsContext.restoreGraphicsState()
        // White preview spans 175 points, with a six-point inset on each side.
        for x in [224, 398] {
          XCTAssertGreaterThan(rep.colorAt(x: x, y: 180)!.redComponent, 0.95)
        }
        XCTAssertLessThan(rep.colorAt(x: 222, y: 180)!.redComponent, 0.2)
        XCTAssertLessThan(rep.colorAt(x: 400, y: 180)!.redComponent, 0.2)
        XCTAssertTrue((219..<405).contains { rep.colorAt(x: $0, y: 285)!.redComponent > 0.4 })
      }
    }
  }
}

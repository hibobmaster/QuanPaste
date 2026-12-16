import AppKit
import QuanVerification
import XCTest

@testable import Quan

final class EditorTests: XCTestCase {
  func testSelectionUsesTopWindowFromCapturedOrder() {
    let backing = ScrollTarget(
      pid: 10, window: 1, bounds: CGRect(x: 0, y: 0, width: 800, height: 500))
    let front = ScrollTarget(
      pid: 20, window: 2, bounds: CGRect(x: 80, y: 50, width: 360, height: 200))
    let snapshot = [front, backing]
    XCTAssertEqual(ScrollTarget.at(front.bounds.center, in: snapshot), front)
    XCTAssertEqual(ScrollTarget.at(CGPoint(x: 50, y: 50), in: snapshot), backing)
    XCTAssertNil(ScrollTarget.at(CGPoint(x: -1, y: 40), in: snapshot))
  }

  func testEndingCaptureReleasesEditorWhilePanelIsStillAlive() {
    onMain {
      _ = NSApplication.shared
      let agent = Agent()
      let frame = CGRect(x: 0, y: 0, width: 64, height: 64)
      let panel = Panel(frame)
      weak var editor: Editor?
      autoreleasepool {
        let context = CGContext(
          data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let view = Editor(context.makeImage()!, frame, false)
        editor = view
        panel.contentView = view
        agent.panels = [panel]
        agent.windows = [ScrollTarget(pid: 1, window: 2, bounds: frame)]
        agent.end()
      }
      XCTAssertTrue(agent.windows.isEmpty)
      XCTAssertTrue(agent.panels.isEmpty)
      XCTAssertNil(panel.contentView)
      XCTAssertNil(editor)
    }
  }

  func testPaddedScreenPixelsMatchFallbackEdges() {
    let rect = CGRect(x: 20, y: 10, width: 40, height: 25)
    func edges(_ bitmap: UInt32) -> Edges {
      let ctx = CGContext(
        data: nil, width: 90, height: 70, bitsPerComponent: 8, bytesPerRow: 384,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: bitmap)!
      ctx.setFillColor(CGColor.white)
      ctx.fill(CGRect(x: 0, y: 0, width: 90, height: 70))
      ctx.setFillColor(CGColor.black)
      ctx.fill(rect)
      return Edges(ctx.makeImage()!)
    }
    let bgra = edges(
      CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
    let rgba = edges(CGImageAlphaInfo.premultipliedLast.rawValue)
    XCTAssertEqual(bgra.map.count, (90 * 70 + 3) / 4)
    XCTAssertEqual(bgra.map, rgba.map)
    XCTAssertNotNil(bgra.box(CGPoint(x: 40, y: 22)))
  }

  func testDownsampledEdgesWithOddWidth() {
    let format =
      CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    let c = CGContext(
      data: nil, width: 3203, height: 119, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: format)!
    c.setFillColor(CGColor.white)
    c.fill(CGRect(x: 3000, y: 19, width: 180, height: 80))
    let edges = Edges(c.makeImage()!)
    XCTAssertEqual(edges.step, 2)
    XCTAssertEqual(edges.map.count, (1601 * 59 + 3) / 4)
    XCTAssertTrue(edges.box(CGPoint(x: 3100, y: 60))?.contains(CGPoint(x: 3150, y: 60)) == true)
  }

  func testSmallPinDoesNotShareFullScreenBuffer() {
    onMain {
      _ = NSApplication.shared
      let c = CGContext(
        data: nil, width: 2048, height: 512, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      let r = CGRect(x: 1400, y: 35, width: 32, height: 24)
      c.setFillColor(CGColor.white)
      c.fill(r)
      let editor = Editor(c.makeImage()!, CGRect(x: 0, y: 0, width: 1024, height: 256), false)
      editor.selection = r
      for tool in [AnnotationTool.move, .redact, .mosaic, .blur] {
        if tool != .move {
          editor.marks = [
            Annotation(
              tool: tool,
              points: [
                CGPoint(x: 1380, y: 25), CGPoint(x: 1416, y: 52),
              ])
          ]
        }
        let shot = editor.crop()!
        XCTAssertEqual(shot.width, 32)
        XCTAssertEqual(shot.height, 24)
        XCTAssertLessThan(shot.bytesPerRow, c.bytesPerRow)
        let reference = editor.rendered()!.cropping(
          to: CGRect(x: 1400, y: 453, width: 32, height: 24))!
        func pixels(_ image: CGImage) -> Data {
          let out = CGContext(
            data: nil, width: 32, height: 24, bitsPerComponent: 8, bytesPerRow: 128,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
          out.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 24))
          return Data(bytes: out.data!, count: 128 * 24)
        }
        XCTAssertEqual(pixels(shot), pixels(reference))
      }
    }
  }

  func testRetinaCrop() {
    onMain {
      _ = NSApplication.shared
      let c = CGContext(
        data: nil, width: 320, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      c.setFillColor(NSColor.white.cgColor)
      c.fill(CGRect(x: 0, y: 0, width: 320, height: 200))
      c.setFillColor(NSColor.red.cgColor)
      let r = CGRect(x: 30, y: 50, width: 100, height: 120)
      c.fill(r)
      let image = c.makeImage()!
      let e = Editor(image, CGRect(x: -160, y: 0, width: 160, height: 100), false)
      XCTAssertEqual(e.scale, 2)
      XCTAssertEqual(e.shift(r, -100, 400).origin, CGPoint(x: 0, y: 80))
      XCTAssertTrue(Edges(image).box(CGPoint(x: 70, y: 100))!.contains(CGPoint(x: 70, y: 100)))
      e.selection = r
      e.draft = Annotation(
        tool: .redact, points: [CGPoint(x: 30, y: 110), CGPoint(x: 130, y: 170)])
      e.commit()
      e.back(false)
      XCTAssertTrue(e.marks.isEmpty)
      e.back(true)
      for iteration in 0..<500 {
        autoreleasepool {
          let shot = e.crop()
          XCTAssertEqual(shot?.width, 100)
          XCTAssertEqual(shot?.height, 120)
        }
        if [0, 99, 249, 499].contains(iteration) {
          var info = mach_task_basic_info()
          var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
          let status = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
              task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
          }
          XCTAssertEqual(status, KERN_SUCCESS)
          print("crop", iteration + 1, "RSS", info.resident_size)
        }
      }
      let bitmap = NSBitmapImageRep(cgImage: e.crop()!)
      XCTAssertEqual(
        bitmap.colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB)?.redComponent ?? 1, 0, accuracy: 0.01)
      XCTAssertEqual(
        bitmap.colorAt(x: 0, y: 119)?.usingColorSpace(.sRGB)?.redComponent ?? 0, 1, accuracy: 0.01)
    }
  }
}
func onMain(_ work: @MainActor @Sendable () -> Void) {
  if Thread.isMainThread {
    MainActor.assumeIsolated(work)
  } else {
    DispatchQueue.main.sync { MainActor.assumeIsolated(work) }
  }
}

extension EditorTests {
  @MainActor func testVisibleTileEqualsFullCompositionAcrossDependentFilters() throws {
    let page = try VerificationPage(width: 840, height: 1900)
    let masks = [
      Annotation(tool: .mosaic, points: [CGPoint(x: 60, y: 350), CGPoint(x: 290, y: 630)]),
      Annotation(tool: .blur, points: [CGPoint(x: 150, y: 440), CGPoint(x: 390, y: 730)]),
      Annotation(tool: .loupe, points: [CGPoint(x: 280, y: 610), CGPoint(x: 540, y: 915)]),
      Annotation(tool: .redact, points: [CGPoint(x: 327, y: 680), CGPoint(x: 470, y: 711)]),
    ]
    let session = EditorSession(ImageDocument(source: page.bitmap, annotations: masks))
    let target = CGRect(x: 312, y: 647, width: 202, height: 117)
    let tile = try XCTUnwrap(session.preview(target))
    XCTAssertTrue(session.preview(target) === tile)
    let full = try XCTUnwrap(session.rendered())
    let reference = try XCTUnwrap(
      RenderPipeline().render(ImageDocument(source: full), region: target))
    XCTAssertEqual(tile.dataProvider?.data as Data?, reference.dataProvider?.data as Data?)
    XCTAssertEqual(tile.height, 117)
    XCTAssertLessThan(tile.bytesPerRow, full.bytesPerRow)
    session.draft = Annotation(tool: .redact, points: [.zero, CGPoint(x: 610, y: 900)])
    let next = try XCTUnwrap(session.preview(target))
    XCTAssertFalse(tile === next)
    XCTAssertEqual(NSBitmapImageRep(cgImage: next).colorAt(x: 15, y: 25)?.greenComponent, 0)
    session.commit()
    XCTAssertFalse(session.preview(target) === tile)
    XCTAssertNil(session.preview(.zero))
    XCTAssertNil(RenderPipeline.bitmap(0, 20))
  }
  @MainActor func testLongImageVisibleWindowAndDraftMask() throws {
    let frame = CGRect(x: 0, y: 0, width: 780, height: 620)
    let image = try XCTUnwrap(RenderPipeline.bitmap(960, 22000)?.makeImage())
    let editor = Editor(image, frame, false, document: ImageDocument(source: image, scale: 2))
    let visible = try XCTUnwrap(editor.canvas?.visiblePixels)
    XCTAssertEqual(visible.maxY, 22000)
    XCTAssertLessThan(visible.height, 1100)
    editor.sourceID = UUID().uuidString
    editor.draft = Annotation(
      tool: .redact, points: [CGPoint(x: 50, y: 21500), CGPoint(x: 450, y: 21700)])
    var prompted = false
    editor.finish(.copy) { _, _, _ in
      prompted = true
      return false
    }
    XCTAssertTrue(prompted)
    XCTAssertTrue(editor.masked)
    let snapshot = try XCTUnwrap(editor.session.snapshot(visible, style: .plain))
    XCTAssertTrue(snapshot.metadata.annotations.isEmpty)
    XCTAssertEqual(
      NSBitmapImageRep(cgImage: snapshot.base).colorAt(x: 100, y: 400)?.alphaComponent, 1)
  }

  @MainActor func testCanvasCropHandlesCanBeDraggedFromOuterImageAndViewportEdges() throws {
    _ = NSApplication.shared
    let frame = CGRect(x: 0, y: 0, width: 800, height: 600)
    let image = try XCTUnwrap(RenderPipeline.bitmap(1600, 8000)?.makeImage())
    let editor = Editor(image, frame, false, document: ImageDocument(source: image, scale: 2))
    let canvas = try XCTUnwrap(editor.canvas)

    func mouse(_ type: NSEvent.EventType, at p: CGPoint) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    // 1. Grab left edge 3pt outside drawingRect and drag inward.
    let leftOutside = CGPoint(x: editor.drawingRect.minX - 3, y: canvas.viewport.midY)
    editor.mouseDown(with: try mouse(.leftMouseDown, at: leftOutside))
    editor.mouseDragged(
      with: try mouse(.leftMouseDragged, at: CGPoint(x: editor.drawingRect.minX + 60, y: canvas.viewport.midY)))
    editor.mouseUp(with: try mouse(.leftMouseUp, at: CGPoint(x: editor.drawingRect.minX + 60, y: canvas.viewport.midY)))
    let afterLeft = try XCTUnwrap(editor.selection)
    XCTAssertGreaterThan(afterLeft.minX, 100)
    XCTAssertEqual(afterLeft.maxX, 1600)

    // 2. Grab right edge 3pt outside drawingRect/viewport even while a drawing tool is active.
    editor.tool = .rectangle
    let rightOutside = CGPoint(x: editor.drawingRect.maxX + 3, y: canvas.viewport.midY)
    editor.mouseDown(with: try mouse(.leftMouseDown, at: rightOutside))
    editor.mouseDragged(
      with: try mouse(.leftMouseDragged, at: CGPoint(x: editor.drawingRect.maxX - 50, y: canvas.viewport.midY)))
    editor.mouseUp(with: try mouse(.leftMouseUp, at: CGPoint(x: editor.drawingRect.maxX - 50, y: canvas.viewport.midY)))
    let afterRight = try XCTUnwrap(editor.selection)
    XCTAssertLessThan(afterRight.maxX, 1520)
    XCTAssertTrue(editor.marks.isEmpty)

    // 3. Grab top edge 3pt above canvas.viewport.maxY and drag downward.
    let topOutside = CGPoint(x: canvas.viewport.midX, y: canvas.viewport.maxY + 3)
    editor.mouseDown(with: try mouse(.leftMouseDown, at: topOutside))
    editor.mouseDragged(
      with: try mouse(.leftMouseDragged, at: CGPoint(x: canvas.viewport.midX, y: canvas.viewport.maxY - 40)))
    editor.mouseUp(with: try mouse(.leftMouseUp, at: CGPoint(x: canvas.viewport.midX, y: canvas.viewport.maxY - 40)))
    let afterTop = try XCTUnwrap(editor.selection)
    XCTAssertLessThan(afterTop.maxY, 7950)
  }
}

import AppKit
import XCTest

@testable import Quan

final class EditorTests: XCTestCase {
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
        agent.windows = [(frame, 1)]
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
        let reference = editor.rendered().cropping(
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
func onMain(_ work: () -> Void) {
  if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
}

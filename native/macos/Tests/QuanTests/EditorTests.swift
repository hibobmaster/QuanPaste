import AppKit
import XCTest

@testable import Quan

final class EditorTests: XCTestCase {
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
      e.draft = Mark(tool: 9, points: [CGPoint(x: 30, y: 110), CGPoint(x: 130, y: 170)])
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
          var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info)/4)
          let status = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
              task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
          }
          XCTAssertEqual(status, KERN_SUCCESS)
          print("crop", iteration+1, "RSS", info.resident_size)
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

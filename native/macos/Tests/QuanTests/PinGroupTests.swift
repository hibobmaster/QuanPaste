import AppKit
import XCTest

@testable import Quan

final class PinGroupTests: XCTestCase {
  func testSoloSelectionAndMovement() {
    onMain {
      _ = NSApplication.shared
      let manager = app.pinManager
      for x in [50, 200, 350] {
        app.pin(NSImage(size: CGSize(width: 80, height: 80)), at: CGPoint(x: x, y: 120))
      }
      let pins = Array(manager.items.suffix(3))
      defer { pins.forEach { $0.closePin() } }
      pins[0].groupName = "A"
      pins[1].groupName = "A"
      XCTAssertEqual(manager.group("A").count, 2)
      manager.toggle(pins[0])
      manager.toggle(pins[1])
      manager.startDragging(pins[0], at: .zero)
      manager.drag(to: CGPoint(x: 12, y: 10))
      manager.endDragging()
      XCTAssertEqual(pins[1].window?.frame.minX, 212)
      XCTAssertEqual(pins[2].window?.frame.minX, 350)
      manager.alpha(manager.targets(pins[1]), delta: -0.3)
      XCTAssertEqual(pins[0].window!.alphaValue, 0.7, accuracy: 0.001)
      manager.visible([pins[2]], false)
      manager.focus(pins[0])
      XCTAssertFalse(pins[1].window!.isVisible)
      manager.exitSolo()
      XCTAssertTrue(pins[1].window!.isVisible)
      XCTAssertFalse(pins[2].window!.isVisible)
      manager.focus(pins[0])
      pins[0].closePin()
      XCTAssertTrue(pins[1].window!.isVisible)
      XCTAssertFalse(manager.selected.contains(pins[0].id))
    }
  }
}

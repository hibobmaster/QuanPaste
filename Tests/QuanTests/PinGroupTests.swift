import AppKit
import XCTest

@testable import Quan

final class PinGroupTests: XCTestCase {
  func testSoloSelectionAndMovement() {
    onMain {
      _ = NSApplication.shared
      let app = AppEnvironment.current.agent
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

extension PinGroupTests {
  @MainActor func testCustomOrderFollowsRenameMergeArchiveAndClose() throws {
    let app = AppEnvironment.current.agent
    let manager = app.pinManager
    for x in [10, 90, 170, 250] {
      app.pin(NSImage(size: CGSize(width: 70, height: 70)), at: CGPoint(x: x, y: 130))
    }
    let pins = Array(manager.items.suffix(4))
    defer {
      pins.forEach { $0.closePin() }
      manager.resetOrder()
    }
    for (pin, name) in zip(pins, ["A", "B", "C", "C"]) { pin.groupName = name }
    manager.reorder("C", to: 0)
    XCTAssertEqual(manager.groups, ["C", "A", "B"])
    manager.rename("A", to: "Z")
    XCTAssertEqual(manager.groups, ["C", "Z", "B"])
    let states = try pins.map { pin in
      var state = try XCTUnwrap(PinState(pin))
      state.rank = manager.groups.firstIndex(of: state.group)
      return try JSONDecoder().decode(PinState.self, from: JSONEncoder().encode(state))
    }
    manager.resetOrder()
    XCTAssertEqual(manager.groups, ["B", "C", "Z"])
    manager.restoreOrder(states.reversed())
    XCTAssertEqual(manager.groups, ["C", "Z", "B"])
    manager.rename("Z", to: "B")
    XCTAssertEqual(manager.groups, ["C", "B"])
    pins[2].closePin()
    XCTAssertEqual(manager.groups, ["C", "B"])
    pins[3].closePin()
    XCTAssertEqual(manager.groupOrder, ["B"])
    manager.reorder("B", to: 1)
    XCTAssertEqual(manager.groups, ["B"])
  }
}

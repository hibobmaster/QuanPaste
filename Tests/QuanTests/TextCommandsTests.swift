import AppKit
import XCTest

@testable import Quan

final class TextCommandsTests: XCTestCase {
  @MainActor func testTextEditingUsesTheFieldAndPreservesClipboardWhenReadOnly() throws {
    _ = NSApplication.shared
    let text = NSTextView(frame: CGRect(x: 0, y: 0, width: 200, height: 50))
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    func send(_ code: UInt16, _ flags: NSEvent.ModifierFlags = .command) -> Bool {
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
        context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
        keyCode: code)!
      return TextCommands.handle(event, in: text, board: board)
    }
    text.string = "测试 8355"
    text.setSelectedRange(NSRange(location: 0, length: 2))
    XCTAssertTrue(send(8))
    XCTAssertEqual(board.string(forType: .string), "测试")
    XCTAssertTrue(send(0))
    XCTAssertEqual(text.selectedRange().length, 7)
    XCTAssertTrue(send(9))
    XCTAssertEqual(text.string, "测试")
    XCTAssertTrue(send(0))
    XCTAssertTrue(send(7))
    XCTAssertEqual(text.string, "")
    text.string = "Read only"
    text.isEditable = false
    text.isSelectable = true
    XCTAssertTrue(send(0))
    XCTAssertTrue(send(7))
    XCTAssertEqual(text.string, "Read only")
    XCTAssertEqual(board.string(forType: .string), "测试")
    XCTAssertTrue(send(8))
    XCTAssertEqual(board.string(forType: .string), "Read only")
    XCTAssertFalse(send(3))
    XCTAssertFalse(send(8, []))
    XCTAssertFalse(send(51, []))
  }
}

import XCTest

@testable import Quan

final class RulesTests: XCTestCase {
  func testShortcuts() throws {
    let defaults = try XCTUnwrap(Rules.parseHotkeys("a,s,h,c,r"))
    XCTAssertEqual(defaults.first, "A")
    XCTAssertNil(Rules.parseHotkeys("A,A,H,C,R"))

    let functionKeys = try XCTUnwrap(Rules.parseHotkeys("F1,F3,H,C,R"))
    XCTAssertEqual(functionKeys[1], "F3")

    let reordered = try XCTUnwrap(Rules.parseHotkeys("CMD+SHIFT+CTRL+2,OFF,OFF,F12,OPT+F2"))
    XCTAssertEqual(reordered.first, "CTRL+SHIFT+CMD+2")

    XCTAssertNil(Rules.parseHotkeys("A,OPT+A,H,C,R"))
    XCTAssertNil(Rules.parseHotkeys("SHIFT+3,S,H,C,R"))
    XCTAssertNil(Rules.parseHotkeys("F13,S,H,C,R"))
    XCTAssertNil(Rules.parseHotkeys("CTRL+CTRL+A,S,H,C,R"))
  }

  func testExtensibleShortcuts() {
    XCTAssertEqual(Rules.shortcutList(text: "a,s,h,c,r,F5,OFF", count: 7), "A,S,H,C,R,F5,OFF")
    XCTAssertNil(Rules.shortcutList(text: "a,s,h,c,r,F5,OPT+A", count: 7))
    XCTAssertNil(Rules.shortcutList(text: "a,s,h,c,r", count: 7))
  }

  func testQualityValidation() {
    XCTAssertNil(ImageExportOptions(quality: 101))
    XCTAssertNil(ImageExportOptions(quality: 0))
    XCTAssertNotNil(ImageExportOptions(quality: 90))
  }

  func testNativeRules() {
    XCTAssertEqual(Rules.coordinate(position: 6.5, scale: 2.0, bound: 100.0), 13.0)
    XCTAssertEqual(Rules.coordinate(position: 12.0, scale: 2.0, bound: 10.0), 10.0)
    XCTAssertEqual(Rules.color(rgb: 0xff0000, mode: 2), "hsl(0, 100%, 50%)")
    XCTAssertEqual(Rules.color(rgb: 255, mode: 0), "#0000FF")
    XCTAssertEqual(Rules.color(rgb: 0x123456, mode: 1), "rgb(18, 52, 86)")
    XCTAssertFalse(Rules.options(format: "JPEG", quality: 90, lossy: false).preserveAlpha)
    XCTAssertEqual(Rules.retained(count: 105, limit: 100), 100)
    XCTAssertEqual(Rules.retained(count: 5, limit: -1), 0)
    XCTAssertNil(Rules.keys(text: "bad"))
  }
}

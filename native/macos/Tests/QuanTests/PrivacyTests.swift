import AppKit
import XCTest
@testable import Quan

final class PrivacyTests: XCTestCase {
  func testPrivacyLinks() {
    for (pane, section) in [(PrivacyPane.screen, "Privacy_ScreenCapture"),
                            (.accessibility, "Privacy_Accessibility")] {
      XCTAssertEqual(pane.url.query, section)
      XCTAssertEqual(NSWorkspace.shared.urlForApplication(toOpen: pane.url)?.lastPathComponent,
                     "System Settings.app")
    }
  }

  func testMenuIcon() {
    onMain {
      let icon = MenuGlyph.image
      XCTAssertTrue(icon.isTemplate)
      XCTAssertEqual(icon.size, NSSize(width: 18, height: 18))
      XCTAssertNotNil(icon.tiffRepresentation)
    }
  }
}

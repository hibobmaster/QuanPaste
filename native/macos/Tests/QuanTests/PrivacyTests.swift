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

  func testPrivacyTabUsesShieldIcon() {
    onMain {
      let prefs = Preferences(fit: { _ in })
      XCTAssertEqual(prefs.symbols[4], "shield")
    }
  }

  @MainActor func testRedactionSubtitleCountsAcrossLocales() throws {
    let previous = defaults.object(forKey: AppLanguage.preferenceKey)
    defer {
      if let previous {
        defaults.set(previous, forKey: AppLanguage.preferenceKey)
      } else {
        defaults.removeObject(forKey: AppLanguage.preferenceKey)
      }
    }

    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    XCTAssertEqual(SensitiveCategory.enabled(prefs).count, SensitiveCategory.allCases.count)
    for category in SensitiveCategory.allCases {
      prefs.set(true, forKey: "skipMask." + category.rawValue)
    }
    XCTAssertEqual(SensitiveCategory.enabled(prefs).count, 0)
    prefs.set(false, forKey: "skipMask." + SensitiveCategory.secret.rawValue)
    XCTAssertEqual(SensitiveCategory.enabled(prefs).count, 1)

    defaults.set(AppLanguage.zhHans.rawValue, forKey: AppLanguage.preferenceKey)
    XCTAssertEqual(
      SensitiveCategory.redactionSubtitle(enabledCount: 0),
      "截图或归档时自动打码密钥、令牌与密码（当前未启用）")
    XCTAssertEqual(
      SensitiveCategory.redactionSubtitle(enabledCount: 3),
      "截图或归档时自动打码密钥、令牌与密码（已启用 3 类规则）")

    defaults.set(AppLanguage.zhHant.rawValue, forKey: AppLanguage.preferenceKey)
    XCTAssertEqual(
      SensitiveCategory.redactionSubtitle(enabledCount: 0),
      "截圖或歸檔時自動遮蔽金鑰、權杖與密碼（目前未啟用）")
    XCTAssertEqual(
      SensitiveCategory.redactionSubtitle(enabledCount: 3),
      "截圖或歸檔時自動遮蔽金鑰、權杖與密碼（已啟用 3 類規則）")

    defaults.set(AppLanguage.en.rawValue, forKey: AppLanguage.preferenceKey)
    XCTAssertEqual(
      SensitiveCategory.redactionSubtitle(enabledCount: 0),
      "Automatically redact keys, tokens, and passwords on capture (currently disabled)")
    XCTAssertEqual(
      SensitiveCategory.redactionSubtitle(enabledCount: 1),
      "Automatically redact keys, tokens, and passwords on capture (1 category enabled)")
    XCTAssertEqual(
      SensitiveCategory.redactionSubtitle(enabledCount: 5),
      "Automatically redact keys, tokens, and passwords on capture (5 categories enabled)")
  }
}

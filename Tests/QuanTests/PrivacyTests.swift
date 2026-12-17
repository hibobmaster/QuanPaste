import AppKit
import XCTest

@testable import Quan

final class PrivacyTests: XCTestCase {
  func testPrivacyLinks() {
    for (pane, section) in [
      (PrivacyPane.screen, "Privacy_ScreenCapture"),
      (.accessibility, "Privacy_Accessibility"),
    ] {
      XCTAssertEqual(pane.url.query, section)
      XCTAssertEqual(
        NSWorkspace.shared.urlForApplication(toOpen: pane.url)?.lastPathComponent,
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
    let defaults = AppEnvironment.current.preferences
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

    XCTAssertEqual(SensitiveCategory.allCases.count, 11)
    XCTAssertEqual(SensitiveCategory.defaultEnabledSet.count, 10)
    XCTAssertFalse(SensitiveCategory.defaultEnabledSet.contains(.driverLicenseResidence))
    XCTAssertEqual(SensitiveCategory.enabled(prefs), SensitiveCategory.defaultEnabledSet)

    SensitiveCategory.save([], to: prefs)
    XCTAssertEqual(SensitiveCategory.enabled(prefs).count, 0)
    SensitiveCategory.save([.secretToken], to: prefs)
    XCTAssertEqual(SensitiveCategory.enabled(prefs), [.secretToken])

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

  func testLegacyEightRuleMigrationToElevenRules() throws {
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    // Simulate legacy v1 user preferences (8 legacy keys)
    prefs.set(true, forKey: "skipMask.phone")  // disabled
    prefs.set(false, forKey: "skipMask.email")  // enabled
    prefs.set(true, forKey: "skipMask.identity")  // disabled
    prefs.set(true, forKey: "skipMask.card")  // disabled
    prefs.set(false, forKey: "skipMask.ip")  // enabled
    prefs.set(true, forKey: "skipMask.secret")  // disabled
    prefs.set(true, forKey: "skipMask.qr")  // disabled
    prefs.set(false, forKey: "skipMask.code")  // enabled

    let migrated = SensitiveCategory.enabled(prefs)
    XCTAssertFalse(migrated.contains(.phoneInternational))
    XCTAssertTrue(migrated.contains(.email))
    XCTAssertFalse(migrated.contains(.cnHkMoTwId))
    XCTAssertFalse(migrated.contains(.bankCreditCard))
    XCTAssertTrue(migrated.contains(.ipAddress))
    XCTAssertFalse(migrated.contains(.secretToken))
    XCTAssertFalse(migrated.contains(.qrCode))
    XCTAssertTrue(migrated.contains(.barcode))

    // New categories use their defaults
    XCTAssertTrue(migrated.contains(.passportTravel))
    XCTAssertTrue(migrated.contains(.overseasNationalId))
    XCTAssertFalse(migrated.contains(.driverLicenseResidence))
    XCTAssertEqual(migrated.count, 5)
    XCTAssertEqual(prefs.integer(forKey: SensitiveCategory.rulesVersionKey), SensitiveCategory.currentRulesVersion)
  }

  @MainActor func testRedactionRulesDraftStateAndRollback() throws {
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    let defaults = AppEnvironment.current.preferences
    let previous = defaults.object(forKey: AppLanguage.preferenceKey)
    defer {
      if let previous {
        defaults.set(previous, forKey: AppLanguage.preferenceKey)
      } else {
        defaults.removeObject(forKey: AppLanguage.preferenceKey)
      }
    }
    defaults.set(AppLanguage.zhHans.rawValue, forKey: AppLanguage.preferenceKey)

    var draft = RedactionRulesDraft(prefs: prefs)
    XCTAssertEqual(draft.enabledCount, 10)
    XCTAssertEqual(draft.totalCount, 11)
    XCTAssertEqual(draft.counterLabel, "已启用 10 / 11 项")
    XCTAssertEqual(draft.toggleAllLabel, "全选")

    // Select All -> 11 / 11 -> label switches to localized "Clear".
    draft.toggleSelectAll()
    XCTAssertEqual(draft.enabledCount, 11)
    XCTAssertEqual(draft.counterLabel, "已启用 11 / 11 项")
    XCTAssertEqual(draft.toggleAllLabel, "清空")

    // Clear -> 0 / 11 -> label switches back to localized "Select All".
    draft.toggleSelectAll()
    XCTAssertEqual(draft.enabledCount, 0)
    XCTAssertEqual(draft.counterLabel, "已启用 0 / 11 项")
    XCTAssertEqual(draft.toggleAllLabel, "全选")

    // Without committing (Cancel), saved preferences remain unchanged at 10 / 11
    XCTAssertEqual(SensitiveCategory.enabled(prefs).count, 10)

    // Reset Defaults restores 10 / 11 (driverLicenseResidence OFF)
    draft.resetToDefaults()
    XCTAssertEqual(draft.enabledCount, 10)
    XCTAssertFalse(draft.contains(.driverLicenseResidence))

    // Toggle driverLicenseResidence ON and commit
    draft.toggle(.driverLicenseResidence)
    XCTAssertEqual(draft.enabledCount, 11)
    draft.commit(to: prefs)
    XCTAssertEqual(SensitiveCategory.enabled(prefs).count, 11)
    XCTAssertTrue(SensitiveCategory.enabled(prefs).contains(.driverLicenseResidence))
  }
}

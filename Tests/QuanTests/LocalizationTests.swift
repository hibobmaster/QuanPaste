import SwiftUI
import XCTest

@testable import Quan

final class LocalizationTests: XCTestCase {
  func testSystemLanguageResolution() {
    XCTAssertEqual(AppLanguage.resolve(selection: .system, preferredLanguages: ["zh-Hans-CN"]), .zhHans)
    XCTAssertEqual(AppLanguage.resolve(selection: .system, preferredLanguages: ["zh-Hans"]), .zhHans)
    XCTAssertEqual(AppLanguage.resolve(selection: .system, preferredLanguages: ["zh-CN"]), .zhHans)
    XCTAssertEqual(AppLanguage.resolve(selection: .system, preferredLanguages: ["zh-SG"]), .zhHans)

    XCTAssertEqual(AppLanguage.resolve(selection: .system, preferredLanguages: ["zh-Hant-TW"]), .zhHant)
    XCTAssertEqual(AppLanguage.resolve(selection: .system, preferredLanguages: ["zh-Hant-HK"]), .zhHant)
    XCTAssertEqual(AppLanguage.resolve(selection: .system, preferredLanguages: ["zh-Hant"]), .zhHant)
    XCTAssertEqual(AppLanguage.resolve(selection: .system, preferredLanguages: ["zh-TW"]), .zhHant)
    XCTAssertEqual(AppLanguage.resolve(selection: .system, preferredLanguages: ["zh-HK"]), .zhHant)
    XCTAssertEqual(AppLanguage.resolve(selection: .system, preferredLanguages: ["zh-MO"]), .zhHant)

    XCTAssertEqual(AppLanguage.resolve(selection: .system, preferredLanguages: ["en-US"]), .en)
    XCTAssertEqual(AppLanguage.resolve(selection: .system, preferredLanguages: ["ja-JP"]), .en)
    XCTAssertEqual(
      AppLanguage.resolve(selection: .system, preferredLanguages: ["fr-FR", "zh-Hant-TW"]), .zhHant)
  }

  func testExplicitLanguageOverridesSystem() {
    XCTAssertEqual(AppLanguage.resolve(selection: .zhHans, preferredLanguages: ["en-US"]), .zhHans)
    XCTAssertEqual(AppLanguage.resolve(selection: .zhHant, preferredLanguages: ["en-US"]), .zhHant)
    XCTAssertEqual(AppLanguage.resolve(selection: .en, preferredLanguages: ["zh-Hans-CN"]), .en)
  }

  func testDefaultSelectionFollowsSystem() throws {
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }

    XCTAssertEqual(AppLanguage.selected(in: prefs), .system)

    prefs.set("zh-Hant", forKey: AppLanguage.preferenceKey)
    XCTAssertEqual(AppLanguage.selected(in: prefs), .zhHant)

    prefs.set("zh-Hans", forKey: AppLanguage.preferenceKey)
    XCTAssertEqual(AppLanguage.selected(in: prefs), .zhHans)

    prefs.set("en", forKey: AppLanguage.preferenceKey)
    XCTAssertEqual(AppLanguage.selected(in: prefs), .en)

    prefs.set("invalid-value", forKey: AppLanguage.preferenceKey)
    XCTAssertEqual(AppLanguage.selected(in: prefs), .system)
  }

  @MainActor func testDynamicLanguageSwitchingUpdatesStrings() {
    let previous = defaults.object(forKey: AppLanguage.preferenceKey)
    defer {
      if let previous {
        defaults.set(previous, forKey: AppLanguage.preferenceKey)
      } else {
        defaults.removeObject(forKey: AppLanguage.preferenceKey)
      }
    }

    defaults.set(AppLanguage.zhHans.rawValue, forKey: AppLanguage.preferenceKey)
    XCTAssertEqual(currentLanguage, .zhHans)
    XCTAssertEqual(tr("设置", "設定", "Settings"), "设置")
    XCTAssertEqual(quantity(2), "2 张")
    XCTAssertEqual(ShortcutAction.capture.name, "截图")
    XCTAssertEqual(CaptureTool.all.first?.title, "移动")
    XCTAssertEqual(LocalBinding.all.first(where: { $0.id == "pin.save" })?.title, "另存为")

    defaults.set(AppLanguage.zhHant.rawValue, forKey: AppLanguage.preferenceKey)
    XCTAssertEqual(currentLanguage, .zhHant)
    XCTAssertEqual(tr("设置", "設定", "Settings"), "設定")
    XCTAssertEqual(quantity(2), "2 張")
    XCTAssertEqual(ShortcutAction.capture.name, "截圖")
    XCTAssertEqual(CaptureTool.all.first?.title, "移動")
    XCTAssertEqual(LocalBinding.all.first(where: { $0.id == "pin.save" })?.title, "另存新檔")

    defaults.set(AppLanguage.en.rawValue, forKey: AppLanguage.preferenceKey)
    XCTAssertEqual(currentLanguage, .en)
    XCTAssertEqual(tr("设置", "設定", "Settings"), "Settings")
    XCTAssertEqual(quantity(1), "1 screenshot")
    XCTAssertEqual(quantity(2), "2 screenshots")
    XCTAssertEqual(ShortcutAction.capture.name, "Capture")
    XCTAssertEqual(CaptureTool.all.first?.title, "Move")
    XCTAssertEqual(LocalBinding.all.first(where: { $0.id == "pin.save" })?.title, "Save as")

    // Verify status bar menu rebuild reflects the active language
    let agent = Agent()
    agent.rebuildStatusMenu()
    XCTAssertEqual(agent.statusMenu?.items.first?.title, "Capture")

    defaults.set(AppLanguage.zhHant.rawValue, forKey: AppLanguage.preferenceKey)
    agent.rebuildStatusMenu()
    XCTAssertEqual(agent.statusMenu?.items.first?.title, "截圖")
  }
}

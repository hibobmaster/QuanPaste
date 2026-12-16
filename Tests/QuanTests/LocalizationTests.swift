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
    // Use a reserved language code so new translations cannot change the fallback cases.
    XCTAssertEqual(AppLanguage.resolve(selection: .system, preferredLanguages: ["qaa"]), .en)
    XCTAssertEqual(
      AppLanguage.resolve(selection: .system, preferredLanguages: ["qaa", "zh-Hant-TW"]), .zhHant)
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
    XCTAssertEqual(currentLanguage, .zhHans)
    XCTAssertEqual(tr("menu.settings"), "设置")
    XCTAssertEqual(quantity(2), "2 张")
    XCTAssertEqual(ShortcutAction.capture.name, "截图")
    XCTAssertEqual(CaptureTool.all.first?.title, "移动")
    XCTAssertEqual(LocalBinding.all.first(where: { $0.id == "pin.save" })?.title, "另存为")

    defaults.set(AppLanguage.zhHant.rawValue, forKey: AppLanguage.preferenceKey)
    XCTAssertEqual(currentLanguage, .zhHant)
    XCTAssertEqual(tr("menu.settings"), "設定")
    XCTAssertEqual(quantity(2), "2 張")
    XCTAssertEqual(ShortcutAction.capture.name, "截圖")
    XCTAssertEqual(CaptureTool.all.first?.title, "移動")
    XCTAssertEqual(LocalBinding.all.first(where: { $0.id == "pin.save" })?.title, "另存新檔")

    defaults.set(AppLanguage.en.rawValue, forKey: AppLanguage.preferenceKey)
    XCTAssertEqual(currentLanguage, .en)
    XCTAssertEqual(tr("menu.settings"), "Settings")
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

  func testLocalizableStringsParityAndFallback() throws {
    let en = try XCTUnwrap(L10n.strings(for: "en"))
    let hans = try XCTUnwrap(L10n.strings(for: "zh-Hans"))
    let hant = try XCTUnwrap(L10n.strings(for: "zh-Hant"))
    XCTAssertGreaterThan(en.count, 400)
    XCTAssertEqual(Set(en.keys), Set(hans.keys))
    XCTAssertEqual(Set(en.keys), Set(hant.keys))

    let regex = try NSRegularExpression(pattern: "%(?:ld|lld|@|d|f)")
    func specifiers(_ s: String) -> [String] {
      let range = NSRange(s.startIndex..<s.endIndex, in: s)
      return regex.matches(in: s, range: range).compactMap {
        Range($0.range, in: s).map { String(s[$0]) }
      }
    }
    for (key, enVal) in en {
      let hansVal = try XCTUnwrap(hans[key])
      let hantVal = try XCTUnwrap(hant[key])
      XCTAssertFalse(enVal.isEmpty, key)
      XCTAssertFalse(hansVal.isEmpty, key)
      XCTAssertFalse(hantVal.isEmpty, key)
      XCTAssertEqual(specifiers(enVal), specifiers(hansVal), key)
      XCTAssertEqual(specifiers(enVal), specifiers(hantVal), key)
    }
    // Missing language code falls back to English; unknown key returns the key itself.
    XCTAssertEqual(L10n.tr("menu.settings", language: .init(rawValue: "zz")), "Settings")
    XCTAssertEqual(L10n.tr("nonexistent.l10n.key", language: .en), "nonexistent.l10n.key")
  }
}

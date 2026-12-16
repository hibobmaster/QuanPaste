package import Foundation
import os

package struct AppLanguage: Hashable, Sendable, Identifiable {
  package static let preferenceKey = "language"
  package static let system = AppLanguage(code: "Auto")
  package static let en = AppLanguage(code: "en")
  package static let zhHans = AppLanguage(code: "zh-Hans")
  package static let zhHant = AppLanguage(code: "zh-Hant")

  package let rawValue: String
  package var id: String { rawValue }

  private init(code: String) {
    self.rawValue = code
  }

  package init?(rawValue: String) {
    if rawValue == Self.system.rawValue {
      self = .system
      return
    }
    guard Self.availableCodes.contains(rawValue) else { return nil }
    self.rawValue = rawValue
  }

  package static var availableCodes: [String] {
    let discovered = Bundle.module.localizations.filter { $0 != "Base" }
    let preferredOrder = ["en", "zh-Hans", "zh-Hant"]
    let known = preferredOrder.filter { discovered.contains($0) }
    let extra = discovered.filter { !preferredOrder.contains($0) }.sorted()
    let combined = known + extra
    return combined.isEmpty ? preferredOrder : combined
  }

  package static var allCases: [AppLanguage] {
    [.system] + availableCodes.map(AppLanguage.init(code:))
  }

  package struct Resolved: Hashable, Sendable {
    package static let en = Resolved(rawValue: "en")
    package static let zhHans = Resolved(rawValue: "zh-Hans")
    package static let zhHant = Resolved(rawValue: "zh-Hant")

    package let rawValue: String
    package init(rawValue: String) { self.rawValue = rawValue }
    package var locale: Locale { Locale(identifier: rawValue) }
  }

  package var displayName: String {
    switch rawValue {
    case Self.system.rawValue: return L10n.tr("language.system")
    case "en": return "English"
    case "zh-Hans": return "简体中文"
    case "zh-Hant": return "繁體中文"
    default:
      return Locale(identifier: rawValue).localizedString(forIdentifier: rawValue)?
        .localizedCapitalized ?? rawValue
    }
  }

  package static func selected(in prefs: UserDefaults = AppEnvironment.current.preferences)
    -> AppLanguage
  {
    guard let raw = prefs.string(forKey: preferenceKey), let value = AppLanguage(rawValue: raw)
    else {
      return .system
    }
    return value
  }

  package static func resolve(
    selection: AppLanguage = selected(),
    preferredLanguages: [String] = Locale.preferredLanguages
  ) -> Resolved {
    switch selection.rawValue {
    case Self.system.rawValue: return resolveSystem(preferredLanguages)
    default: return Resolved(rawValue: selection.rawValue)
    }
  }

  package static func resolveSystem(_ preferredLanguages: [String]) -> Resolved {
    let matched = Bundle.preferredLocalizations(
      from: availableCodes,
      forPreferences: preferredLanguages
    ).first
    return Resolved(rawValue: matched ?? "en")
  }
}

package var currentLanguage: AppLanguage.Resolved { AppLanguage.resolve() }

package enum L10n {
  private static let bundles = OSAllocatedUnfairLock<[String: Bundle]>(initialState: [:])
  private static let missingSentinel = "__QUANPASTE_MISSING_L10N__"

  private static func bundle(for code: String) -> Bundle? {
    if let cached = bundles.withLock({ $0[code] }) { return cached }
    guard let path = Bundle.module.path(forResource: code, ofType: "lproj"),
      let lproj = Bundle(path: path)
    else { return nil }
    bundles.withLock { $0[code] = lproj }
    return lproj
  }

  package static func strings(for code: String) -> [String: String]? {
    guard let url = bundle(for: code)?.url(forResource: "Localizable", withExtension: "strings"),
      let dict = NSDictionary(contentsOf: url) as? [String: String]
    else { return nil }
    return dict
  }

  package static func tr(_ key: String, language: AppLanguage.Resolved = currentLanguage) -> String
  {
    if let lproj = bundle(for: language.rawValue) {
      let value = lproj.localizedString(forKey: key, value: missingSentinel, table: nil)
      if value != missingSentinel { return value }
    }
    if language != .en, let fallback = bundle(for: AppLanguage.Resolved.en.rawValue) {
      let value = fallback.localizedString(forKey: key, value: missingSentinel, table: nil)
      if value != missingSentinel { return value }
    }
    return key
  }

  package static func tr(
    _ key: String, _ args: any CVarArg..., language: AppLanguage.Resolved = currentLanguage
  ) -> String {
    let format = tr(key, language: language)
    return String(format: format, locale: language.locale, arguments: args)
  }
}

func tr(_ key: String) -> String {
  L10n.tr(key)
}

func tr(_ key: String, _ args: any CVarArg...) -> String {
  let format = L10n.tr(key)
  return String(format: format, locale: currentLanguage.locale, arguments: args)
}

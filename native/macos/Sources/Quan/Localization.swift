import Foundation

enum AppLanguage: String, CaseIterable {
  case system = "Auto"
  case en = "en"
  case zhHans = "zh-Hans"
  case zhHant = "zh-Hant"

  static let preferenceKey = "language"

  enum Resolved: String, Equatable {
    case en = "en"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"

    var locale: Locale { Locale(identifier: rawValue) }
  }

  var displayName: String {
    switch self {
    case .system: return tr("跟随系统", "跟隨系統", "System")
    case .en: return "English"
    case .zhHans: return "简体中文"
    case .zhHant: return "繁體中文"
    }
  }

  static func selected(in prefs: UserDefaults = defaults) -> AppLanguage {
    guard let raw = prefs.string(forKey: preferenceKey), let value = AppLanguage(rawValue: raw)
    else {
      return .system
    }
    return value
  }

  static func resolve(
    selection: AppLanguage = selected(),
    preferredLanguages: [String] = Locale.preferredLanguages
  ) -> Resolved {
    switch selection {
    case .en: return .en
    case .zhHans: return .zhHans
    case .zhHant: return .zhHant
    case .system: return resolveSystem(preferredLanguages)
    }
  }

  static func resolveSystem(_ preferredLanguages: [String]) -> Resolved {
    let matched = Bundle.preferredLocalizations(
      from: ["en", "zh-Hans", "zh-Hant"],
      forPreferences: preferredLanguages
    ).first
    switch matched {
    case "zh-Hant": return .zhHant
    case "zh-Hans": return .zhHans
    default: return .en
    }
  }
}

var currentLanguage: AppLanguage.Resolved { AppLanguage.resolve() }
var zh: Bool { currentLanguage != .en }

func tr(_ hans: String, _ hant: String, _ en: String) -> String {
  switch currentLanguage {
  case .zhHans: return hans
  case .zhHant: return hant
  case .en: return en
  }
}

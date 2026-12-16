import AppKit
import Darwin
import SwiftUI

enum SensitiveGroup: String, CaseIterable, Identifiable {
  case identityTravel
  case contactFinancial
  case developerCodes

  var id: String { rawValue }

  var title: String {
    switch self {
    case .identityTravel:
      return tr("redaction.identity_travel_documents")
    case .contactFinancial:
      return tr("redaction.contact_financial")
    case .developerCodes:
      return tr("redaction.developer_visual_codes")
    }
  }

  var categories: [SensitiveCategory] {
    SensitiveCategory.allCases.filter { $0.group == self }
  }
}

enum SensitiveCategory: String, CaseIterable, Identifiable, Hashable {
  case passportTravel = "passport_travel"
  case cnHkMoTwId = "cn_hkmotw_id"
  case overseasNationalId = "overseas_national_id"
  case driverLicenseResidence = "driver_license_residence"
  case phoneInternational = "phone_international"
  case email = "email"
  case bankCreditCard = "bank_credit_card"
  case secretToken = "secret_token"
  case ipAddress = "ip_address"
  case qrCode = "qr_code"
  case barcode = "barcode"

  var id: String { rawValue }

  var group: SensitiveGroup {
    switch self {
    case .passportTravel, .cnHkMoTwId, .overseasNationalId, .driverLicenseResidence:
      return .identityTravel
    case .phoneInternational, .email, .bankCreditCard:
      return .contactFinancial
    case .secretToken, .ipAddress, .qrCode, .barcode:
      return .developerCodes
    }
  }

  var defaultEnabled: Bool {
    self != .driverLicenseResidence
  }

  var legacyRawValue: String? {
    switch self {
    case .cnHkMoTwId: return "identity"
    case .phoneInternational: return "phone"
    case .email: return "email"
    case .bankCreditCard: return "card"
    case .secretToken: return "secret"
    case .ipAddress: return "ip"
    case .qrCode: return "qr"
    case .barcode: return "code"
    case .passportTravel, .overseasNationalId, .driverLicenseResidence:
      return nil
    }
  }

  var title: String {
    switch self {
    case .passportTravel:
      return tr("redaction.passports_travel_docs")
    case .cnHkMoTwId:
      return tr("redaction.china_hk_mo_tw")
    case .overseasNationalId:
      return tr("redaction.global_national_tax_ids")
    case .driverLicenseResidence:
      return tr("redaction.driver_s_licenses_permits")
    case .phoneInternational:
      return tr("redaction.mobile_global_phones")
    case .email:
      return tr("redaction.email_addresses")
    case .bankCreditCard:
      return tr("redaction.bank_credit_cards")
    case .secretToken:
      return tr("redaction.secrets_api_tokens")
    case .ipAddress:
      return tr("redaction.ip_addresses")
    case .qrCode:
      return tr("redaction.qr_codes")
    case .barcode:
      return tr("redaction.barcodes")
    }
  }

  var subtitle: String {
    switch self {
    case .passportTravel:
      return tr("redaction.passports_visas_icao_mrz")
    case .cnHkMoTwId:
      return tr("redaction.resident_id_hkid_tw")
    case .overseasNationalId:
      return tr("redaction.us_ssn_sg_nric")
    case .driverLicenseResidence:
      return tr("redaction.licenses_residence_permit_ids")
    case .phoneInternational:
      return tr("redaction.mobile_1_44_65")
    case .email:
      return tr("redaction.personal_work_email_addresses")
    case .bankCreditCard:
      return tr("redaction.unionpay_visa_mastercard_amex")
    case .secretToken:
      return tr("redaction.api_keys_tokens_jwts")
    case .ipAddress:
      return tr("redaction.ipv4_ipv6_network_addresses")
    case .qrCode:
      return tr("redaction.login_payment_share_qr")
    case .barcode:
      return tr("redaction.shipping_ticket_item_barcodes")
    }
  }

  static let defaultEnabledSet: Set<Self> = Set(allCases.filter(\.defaultEnabled))
  static let rulesVersionKey = "redactionRulesVersion"
  static let currentRulesVersion = 2

  static func preferenceKey(for category: Self) -> String {
    "skipMask." + category.rawValue
  }

  static func migrateIfNeeded(_ prefs: UserDefaults = AppEnvironment.current.preferences) {
    guard prefs.integer(forKey: rulesVersionKey) < currentRulesVersion else { return }
    for category in allCases {
      let newKey = preferenceKey(for: category)
      guard prefs.object(forKey: newKey) == nil else { continue }
      if let legacy = category.legacyRawValue, legacy != category.rawValue {
        let legacyKey = "skipMask." + legacy
        if prefs.object(forKey: legacyKey) != nil {
          prefs.set(prefs.bool(forKey: legacyKey), forKey: newKey)
        }
      }
    }
    prefs.set(currentRulesVersion, forKey: rulesVersionKey)
  }

  static func enabled(_ prefs: UserDefaults = AppEnvironment.current.preferences) -> Set<Self> {
    migrateIfNeeded(prefs)
    return Set(
      allCases.filter { category in
        let key = preferenceKey(for: category)
        if prefs.object(forKey: key) != nil {
          return !prefs.bool(forKey: key)
        }
        if let legacy = category.legacyRawValue, legacy != category.rawValue {
          let legacyKey = "skipMask." + legacy
          if prefs.object(forKey: legacyKey) != nil {
            return !prefs.bool(forKey: legacyKey)
          }
        }
        return category.defaultEnabled
      }
    )
  }

  static func save(
    _ selection: Set<Self>, to prefs: UserDefaults = AppEnvironment.current.preferences
  ) {
    for category in allCases {
      prefs.set(!selection.contains(category), forKey: preferenceKey(for: category))
    }
    prefs.set(currentRulesVersion, forKey: rulesVersionKey)
  }

  static func redactionSubtitle(enabledCount: Int) -> String {
    if enabledCount > 0 {
      return tr(enabledCount == 1 ? "redaction.subtitle.one" : "redaction.subtitle.other", enabledCount)
    }
    return tr("redaction.automatically_redact_keys_tokens")
  }
}


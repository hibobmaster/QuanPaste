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
      return tr("身份与旅行证件", "身分與旅行證件", "Identity & Travel Documents")
    case .contactFinancial:
      return tr("通讯与金融账户", "通訊與金融帳戶", "Contact & Financial")
    case .developerCodes:
      return tr("开发技术与图形码", "開發技術與圖形碼", "Developer & Visual Codes")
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
      return tr("护照与国际旅行证件", "護照與國際旅行證件", "Passports & Travel Docs")
    case .cnHkMoTwId:
      return tr("中国及港澳台证件", "中國及港澳台證件", "China & HK/MO/TW IDs")
    case .overseasNationalId:
      return tr("海外国民证件与税号", "海外國民證件與稅號", "Global National & Tax IDs")
    case .driverLicenseResidence:
      return tr("驾驶证与居留许可", "駕照與居留許可", "Driver's Licenses & Permits")
    case .phoneInternational:
      return tr("手机与国际电话", "手機與國際電話", "Mobile & Global Phones")
    case .email:
      return tr("电子邮箱", "電子郵件", "Email Addresses")
    case .bankCreditCard:
      return tr("银行卡与信用卡", "銀行卡與信用卡", "Bank & Credit Cards")
    case .secretToken:
      return tr("常见密钥与令牌", "常見金鑰與權杖", "Secrets & API Tokens")
    case .ipAddress:
      return tr("IP 地址", "IP 位址", "IP Addresses")
    case .qrCode:
      return tr("二维码", "行動條碼", "QR Codes")
    case .barcode:
      return tr("条形码", "條碼", "Barcodes")
    }
  }

  var subtitle: String {
    switch self {
    case .passportTravel:
      return tr("各国护照号、签证及 MRZ 机读码", "各國護照號、簽證及 MRZ 機讀碼", "Passports, visas & ICAO MRZ")
    case .cnHkMoTwId:
      return tr("居民身份证、港澳台身份证与通行证", "居民身分證、港澳台身分證與通行證", "Resident ID, HKID, TW ID & permits")
    case .overseasNationalId:
      return tr("美国 SSN、新加坡 NRIC、英国 NIN 等", "美國 SSN、新加坡 NRIC、英國 NIN 等", "US SSN, SG NRIC, UK NIN, KR RRN")
    case .driverLicenseResidence:
      return tr("国内外常见驾照与居留卡编号", "國內外常見駕照與居留卡編號", "Licenses & residence permit IDs")
    case .phoneInternational:
      return tr("国内手机号及 +1 / +44 / +65 等国际号", "國內手機號及 +1 / +44 / +65 等國際號碼", "Mobile & +1 / +44 / +65 numbers")
    case .email:
      return tr("个人与企业标准邮箱地址", "個人與企業標準電子郵件地址", "Personal & work email addresses")
    case .bankCreditCard:
      return tr("银联、Visa、Mastercard、Amex 卡号", "銀聯、Visa、Mastercard、Amex 卡號", "UnionPay, Visa, Mastercard, Amex")
    case .secretToken:
      return tr("API Key、Token、JWT 与私钥片段", "API Key、Token、JWT 與私鑰片段", "API keys, tokens, JWTs & keys")
    case .ipAddress:
      return tr("IPv4 与 IPv6 网络地址", "IPv4 與 IPv6 網路位址", "IPv4 & IPv6 network addresses")
    case .qrCode:
      return tr("登录码、收款码与分享二维码", "登入碼、收款碼與分享行動條碼", "Login, payment & share QR codes")
    case .barcode:
      return tr("快递面单、票据与商品条形码", "快遞面單、票據與商品條碼", "Shipping, ticket & item barcodes")
    }
  }

  static let defaultEnabledSet: Set<Self> = Set(allCases.filter(\.defaultEnabled))
  static let rulesVersionKey = "redactionRulesVersion"
  static let currentRulesVersion = 2

  static func preferenceKey(for category: Self) -> String {
    "skipMask." + category.rawValue
  }

  static func migrateIfNeeded(_ prefs: UserDefaults = defaults) {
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

  static func enabled(_ prefs: UserDefaults = defaults) -> Set<Self> {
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

  static func save(_ selection: Set<Self>, to prefs: UserDefaults = defaults) {
    for category in allCases {
      prefs.set(!selection.contains(category), forKey: preferenceKey(for: category))
    }
    prefs.set(currentRulesVersion, forKey: rulesVersionKey)
  }

  static func redactionSubtitle(enabledCount: Int) -> String {
    if enabledCount > 0 {
      return tr(
        "截图或归档时自动打码密钥、令牌与密码（已启用 \(enabledCount) 类规则）",
        "截圖或歸檔時自動遮蔽金鑰、權杖與密碼（已啟用 \(enabledCount) 類規則）",
        "Automatically redact keys, tokens, and passwords on capture (\(enabledCount) "
          + (enabledCount == 1 ? "category" : "categories") + " enabled)"
      )
    }
    return tr(
      "截图或归档时自动打码密钥、令牌与密码（当前未启用）",
      "截圖或歸檔時自動遮蔽金鑰、權杖與密碼（目前未啟用）",
      "Automatically redact keys, tokens, and passwords on capture (currently disabled)"
    )
  }
}

struct SensitiveDetector {
  enum AnchorScope: Hashable {
    case passport
    case travelPermit
    case usTaxId
    case canadaSin
    case japanMyNumber
    case driverLicense
  }

  var enabled = SensitiveCategory.enabled()

  // MARK: - Compiled Regexes

  private static let emailRegex = try! NSRegularExpression(
    pattern: #"(?i)[\w.%+\-]+@[\w.\-]+\.[a-z]{2,63}"#)
  private static let cnPhoneRegex = try! NSRegularExpression(
    pattern: #"(?<!\d)(?:\+?86[\s\-]?)?1[3-9]\d[\s\-]?\d{4}[\s\-]?\d{4}(?!\d)"#)
  private static let intlPhoneRegex = try! NSRegularExpression(
    pattern: #"(?<![A-Za-z0-9:])\+[1-9](?:[\s().\-]*\d){7,14}(?![A-Za-z0-9])"#)
  private static let usLocalPhoneRegex = try! NSRegularExpression(
    pattern: #"(?<!\d)(?:\(\d{3}\)\s?\d{3}[ \-]\d{4}|\d{3}[ \-]\d{3}[ \-]\d{4})(?!\d)"#)

  private static let cnIDRegex = try! NSRegularExpression(
    pattern: #"(?<![A-Za-z0-9])[1-9](?:[ -]?\d){16}[ -]?[0-9Xx](?![A-Za-z0-9])"#)
  private static let hkidRegex = try! NSRegularExpression(
    pattern: #"(?<![A-Za-z0-9])[A-Z]{1,2}[0-9]{6}(?:\([0-9A]\)|[0-9A])(?![A-Za-z0-9])"#)
  private static let twIDRegex = try! NSRegularExpression(
    pattern: #"(?<![A-Za-z0-9])[A-Z][1289][0-9]{8}(?![A-Za-z0-9])"#)
  private static let hmPermitDirectRegex = try! NSRegularExpression(
    pattern: #"(?<![A-Za-z0-9])[HM][0-9]{10}(?![A-Za-z0-9])"#)
  private static let permitAnchoredRegex = try! NSRegularExpression(
    pattern: #"(?<![A-Za-z0-9])(?:[HM][0-9]{8}|[0-9]{8})(?![A-Za-z0-9])"#)

  private static let mrzLineRegex = try! NSRegularExpression(
    pattern: #"(?<![A-Z0-9<])[A-Z0-9<]{24,44}(?![A-Z0-9<])"#)
  private static let passportTokenRegex = try! NSRegularExpression(
    pattern: #"(?<![A-Za-z0-9])[A-Z]{0,2}[0-9]{6,9}[A-Z0-9]?(?![A-Za-z0-9])"#)

  private static let sgNricRegex = try! NSRegularExpression(
    pattern: #"(?<![A-Za-z0-9])[STFGM][0-9]{7}[A-Z](?![A-Za-z0-9])"#)
  private static let ukNinRegex = try! NSRegularExpression(
    pattern:
      #"(?<![A-Za-z0-9])(?!(?:BG|GB|NK|KN|TN|NT|ZZ))(?:QQ|[A-CEGHJ-PR-TW-Z][A-CEGHJ-NPR-TW-Z])(?:\s?[0-9]{2}){3}\s?[A-D](?![A-Za-z0-9])"#
  )
  private static let usSsnHyphenRegex = try! NSRegularExpression(
    pattern: #"(?<![\d+\-])(?!000|666|9\d\d)\d{3}-(?!00)\d{2}-(?!0000)\d{4}(?![\d\-])"#)
  private static let usItinHyphenRegex = try! NSRegularExpression(
    pattern: #"(?<![\d+\-])9\d{2}-(?:5\d|6[0-5]|7\d|8[0-8]|9[0-2]|9[4-9])-(?!0000)\d{4}(?![\d\-])"#
  )
  private static let usTaxAnchoredRegex = try! NSRegularExpression(
    pattern: #"(?<!\d)(?:\d{3}\s\d{2}\s\d{4}|\d{9})(?!\d)"#)
  private static let krRrnRegex = try! NSRegularExpression(
    pattern: #"(?<!\d)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])-[1-8]\d{6}(?!\d)"#)
  private static let caSinRegex = try! NSRegularExpression(
    pattern: #"(?<!\d)\d{3}[\s\-]?\d{3}[\s\-]?\d{3}(?!\d)"#)
  private static let jpMyNumberRegex = try! NSRegularExpression(
    pattern: #"(?<!\d)\d{4}[\s\-]?\d{4}[\s\-]?\d{4}(?!\d)"#)

  private static let driverLicenseTokenRegex = try! NSRegularExpression(
    pattern: #"(?<![A-Za-z0-9])[A-Z0-9][A-Z0-9\- ]{4,18}[A-Z0-9](?![A-Za-z0-9])"#)

  private static let cardRegex = try! NSRegularExpression(
    pattern: #"(?<![\d\-])\d(?:[ \-]\d|\d){12,18}(?![\d\-])"#)

  private static let ipRegex = try! NSRegularExpression(
    pattern:
      #"(?i)(?<![a-f\d:])(?:[a-f\d]{0,4}:){2,7}(?:(?:\d{1,3}\.){3}\d{1,3}|[a-f\d]{0,4})(?![a-f\d:]|\.\d)|(?<![A-Za-z\d.])(?:\d{1,3}\.){3}\d{1,3}(?![A-Za-z\d]|\.\d)"#
  )

  private static let secretRegex = try! NSRegularExpression(
    pattern:
      #"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----|(?i)\b(?:sk-[a-z0-9_\-]{12,}|gh[pousr]_[a-z0-9_]{16,}|github_pat_[a-z0-9_]{16,}|AKIA[A-Z0-9]{16}|AIza[\w\-]{20,}|xox[baprs]-[\w\-]{10,}|eyJ[\w\-]+\.[\w\-]+\.[\w\-]+)|(?:\b(?:api[ _-]?key|password|secret|token|bearer)|密码|密钥)(?:\s*[:=：]\s*|\s+)["']?[^\s"']{6,}"#
  )

  // MARK: - Context-Anchor Keywords

  private static let anchorKeywords: [AnchorScope: [String]] = [
    .passport: [
      "passport number", "passport no", "passport",
      "护照号码", "护照号", "护照",
      "護照號碼", "護照號", "護照",
      "パスポート番号", "パスポート", "旅券番号",
      "여권번호", "여권",
      "passeport", "reisepass", "pasaporte",
      "document number", "document no", "doc no",
      "travel document", "travel doc",
      "visa number", "visa no", "签证号", "簽證號",
    ],
    .travelPermit: [
      "通行证", "通行證", "回乡证", "回鄉證", "台胞证", "台胞證",
      "身份证", "身分證", "證件", "证件", "permit", "id",
    ],
    .usTaxId: [
      "social security", "ssn", "itin", "tax id", "tin",
    ],
    .canadaSin: [
      "social insurance", "sin", "nas",
    ],
    .japanMyNumber: [
      "マイナンバー", "個人番号", "my number",
    ],
    .driverLicense: [
      "driver's license", "drivers license", "driver license",
      "driving licence", "driving license", "driver lic",
      "dln", "dl",
      "驾驶证号", "驾驶证", "驾照号", "驾照", "駕照號", "駕照",
      "運転免許証", "運転免許",
      "residence permit", "resident card", "permanent resident",
      "green card", "uscis",
      "居留许可", "居留許可", "居留证", "居留證", "在留カード",
    ],
  ]

  // MARK: - Validation & Checksum Helpers

  private static let validChinaProvinceCodes: Set<Int> = [
    11, 12, 13, 14, 15,
    21, 22, 23,
    31, 32, 33, 34, 35, 36, 37,
    41, 42, 43, 44, 45, 46,
    50, 51, 52, 53, 54,
    61, 62, 63, 64, 65,
    71, 81, 82, 83,
  ]

  private static let taiwanRegionCodes: [Character: Int] = [
    "A": 10, "B": 11, "C": 12, "D": 13, "E": 14, "F": 15, "G": 16, "H": 17, "I": 34,
    "J": 18, "K": 19, "L": 20, "M": 21, "N": 22, "O": 35, "P": 23, "Q": 24, "R": 25,
    "S": 26, "T": 27, "U": 28, "V": 29, "W": 32, "X": 30, "Y": 31, "Z": 33,
  ]

  private static let ituOneDigitCodes: Set<String> = ["1", "7"]
  private static let ituTwoDigitCodes: Set<String> = [
    "20", "27", "30", "31", "32", "33", "34", "36", "39",
    "40", "41", "43", "44", "45", "46", "47", "48", "49",
    "51", "52", "53", "54", "55", "56", "57", "58",
    "60", "61", "62", "63", "64", "65", "66",
    "81", "82", "84", "86",
    "90", "91", "92", "93", "94", "95", "98",
  ]
  private static let ituThreeDigitCodes: Set<String> = [
    "211", "212", "213", "216", "218", "220", "221", "222", "223", "224", "225", "226", "227",
    "228", "229", "230", "231", "232", "233", "234", "235", "236", "237", "238", "239", "240",
    "241", "242", "243", "244", "245", "246", "248", "249", "250", "251", "252", "253", "254",
    "255", "256", "257", "258", "260", "261", "262", "263", "264", "265", "266", "267", "268",
    "269", "290", "291", "297", "298", "299",
    "350", "351", "352", "353", "354", "355", "356", "357", "358", "359",
    "370", "371", "372", "373", "374", "375", "376", "377", "378", "380", "381", "382", "383",
    "385", "386", "387", "389",
    "420", "421", "423",
    "500", "501", "502", "503", "504", "505", "506", "507", "508", "509",
    "590", "591", "592", "593", "594", "595", "596", "597", "598", "599",
    "670", "672", "673", "674", "675", "676", "677", "678", "679",
    "680", "681", "682", "683", "685", "686", "687", "688", "689", "690", "691", "692",
    "850", "852", "853", "855", "856", "880", "886",
    "960", "961", "962", "963", "964", "965", "966", "967", "968",
    "970", "971", "972", "973", "974", "975", "976", "977",
    "992", "993", "994", "995", "996", "998",
  ]

  static func passesLuhn(_ digits: [Int]) -> Bool {
    guard !digits.isEmpty else { return false }
    var sum = 0
    for (i, d) in digits.reversed().enumerated() {
      let n = i % 2 == 0 ? d : 2 * d
      sum += n > 9 ? n - 9 : n
    }
    return sum % 10 == 0
  }

  static func isCalendarDateDigits(_ digitsOnly: String) -> Bool {
    guard digitsOnly.count == 8, digitsOnly.allSatisfy(\.isASCII),
      digitsOnly.allSatisfy(\.isNumber),
      let year = Int(digitsOnly.prefix(4)),
      let month = Int(digitsOnly.dropFirst(4).prefix(2)),
      let day = Int(digitsOnly.dropFirst(6).prefix(2)),
      (1900...2099).contains(year), (1...12).contains(month), (1...31).contains(day)
    else { return false }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return DateComponents(calendar: calendar, year: year, month: month, day: day).isValidDate
  }

  static func icaoCheckDigit(_ field: String) -> Int? {
    let weights = [7, 3, 1]
    var sum = 0
    for (index, char) in field.enumerated() {
      let value: Int
      if char == "<" {
        value = 0
      } else if let ascii = char.asciiValue {
        if ascii >= 48 && ascii <= 57 {
          value = Int(ascii - 48)
        } else if ascii >= 65 && ascii <= 90 {
          value = Int(ascii - 65) + 10
        } else {
          return nil
        }
      } else {
        return nil
      }
      sum += value * weights[index % 3]
    }
    return sum % 10
  }

  static func validMRZ(_ candidate: String) -> Bool {
    guard (24...44).contains(candidate.count) else { return false }
    let chars = Array(candidate)
    guard chars.allSatisfy({ $0 == "<" || ($0.isASCII && ($0.isNumber || ($0 >= "A" && $0 <= "Z"))) })
    else { return false }

    // TD3 Line 2 (44 chars): doc[0..8] + cd[9] + nat[10..12] + dob[13..18] + cd[19] + sex[20] + exp[21..26] + cd[27] + opt[28..41] + cd[42] + final[43]
    if chars.count == 44, let docCD = chars[9].wholeNumberValue,
      let dobCD = chars[19].wholeNumberValue, let expCD = chars[27].wholeNumberValue,
      ["M", "F", "<"].contains(chars[20])
    {
      let docField = String(chars[0..<9])
      let dobField = String(chars[13..<19])
      let expField = String(chars[21..<27])
      if dobField.allSatisfy(\.isNumber) && expField.allSatisfy(\.isNumber) {
        let checks = [
          icaoCheckDigit(docField) == docCD,
          icaoCheckDigit(dobField) == dobCD,
          icaoCheckDigit(expField) == expCD,
        ].filter { $0 }.count
        if checks >= 2 { return true }
      }
    }

    // TD2 Line 2 (36 chars)
    if chars.count == 36, let docCD = chars[9].wholeNumberValue,
      let dobCD = chars[19].wholeNumberValue, let expCD = chars[27].wholeNumberValue,
      ["M", "F", "<"].contains(chars[20])
    {
      let docField = String(chars[0..<9])
      let dobField = String(chars[13..<19])
      let expField = String(chars[21..<27])
      if dobField.allSatisfy(\.isNumber) && expField.allSatisfy(\.isNumber) {
        let checks = [
          icaoCheckDigit(docField) == docCD,
          icaoCheckDigit(dobField) == dobCD,
          icaoCheckDigit(expField) == expCD,
        ].filter { $0 }.count
        if checks >= 2 { return true }
      }
    }

    // TD1 Line 2 (30 chars): dob[0..5] + cd[6] + sex[7] + exp[8..13] + cd[14] + nat[15..17] + opt[18..28] + cd[29]
    if chars.count == 30, let dobCD = chars[6].wholeNumberValue,
      let expCD = chars[14].wholeNumberValue, ["M", "F", "<"].contains(chars[7])
    {
      let dobField = String(chars[0..<6])
      let expField = String(chars[8..<14])
      if dobField.allSatisfy(\.isNumber) && expField.allSatisfy(\.isNumber),
        icaoCheckDigit(dobField) == dobCD, icaoCheckDigit(expField) == expCD
      {
        return true
      }
    }

    // TD1/TD2/TD3 Line 1 or general MRZ line with chevron fillers `<<`
    if candidate.contains("<<") {
      let chevronCount = chars.filter { $0 == "<" }.count
      let startsWithDocType = ["P", "V", "I", "A", "C"].contains(chars[0])
      if chevronCount >= 3 || (startsWithDocType && (chars[1] == "<" || chars[1].isLetter)) {
        return true
      }
    }
    return false
  }

  static func validPassportToken(_ token: String) -> Bool {
    guard (6...10).contains(token.count) else { return false }
    let digits = token.filter(\.isNumber)
    guard digits.count >= 5 else { return false }
    if token.count == 8, digits.count == 8, isCalendarDateDigits(token) { return false }
    return true
  }

  static func validID(_ value: String) -> Bool {
    let chars = Array(value.uppercased().filter { $0.isNumber || $0 == "X" })
    guard chars.count == 18 else { return false }
    guard let province = Int(String(chars[0..<2])), validChinaProvinceCodes.contains(province)
    else { return false }
    let numbers = chars.prefix(17).compactMap(\.wholeNumberValue)
    guard numbers.count == 17, let year = Int(String(chars[6..<10])),
      let month = Int(String(chars[10..<12])), let day = Int(String(chars[12..<14])),
      (1900...2099).contains(year)
    else { return false }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let birthday = DateComponents(calendar: calendar, year: year, month: month, day: day)
    guard birthday.isValidDate, let date = birthday.date, date <= Date() else { return false }
    let weights = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2]
    let checksum = zip(numbers, weights).reduce(0) { $0 + $1.0 * $1.1 }
    return chars[17] == Array("10X98765432")[checksum % 11]
  }

  static func validHKID(_ value: String) -> Bool {
    let cleaned = value.uppercased().filter { $0 != "(" && $0 != ")" }
    let chars = Array(cleaned)
    guard chars.count == 8 || chars.count == 9 else { return false }
    func letterVal(_ c: Character) -> Int? {
      guard let ascii = c.asciiValue, ascii >= 65 && ascii <= 90 else { return nil }
      return Int(ascii - 65) + 10
    }
    var sum = 0
    let digitStart: Int
    if chars.count == 8 {
      guard let l1 = letterVal(chars[0]) else { return false }
      sum = 36 * 9 + l1 * 8
      digitStart = 1
    } else {
      guard let l1 = letterVal(chars[0]), let l2 = letterVal(chars[1]) else { return false }
      sum = l1 * 9 + l2 * 8
      digitStart = 2
    }
    let weights = [7, 6, 5, 4, 3, 2]
    for (offset, weight) in weights.enumerated() {
      guard let d = chars[digitStart + offset].wholeNumberValue else { return false }
      sum += d * weight
    }
    let checkChar = chars[chars.count - 1]
    let checkVal: Int
    if checkChar == "A" {
      checkVal = 10
    } else if let d = checkChar.wholeNumberValue {
      checkVal = d
    } else {
      return false
    }
    sum += checkVal
    return sum % 11 == 0
  }

  static func validTaiwanID(_ value: String) -> Bool {
    let chars = Array(value.uppercased())
    guard chars.count == 10, let region = taiwanRegionCodes[chars[0]] else { return false }
    let rest = chars.dropFirst().compactMap(\.wholeNumberValue)
    guard rest.count == 9, [1, 2, 8, 9].contains(rest[0]) else { return false }
    let digits = [region / 10, region % 10] + rest
    let weights = [1, 9, 8, 7, 6, 5, 4, 3, 2, 1, 1]
    let sum = zip(digits, weights).reduce(0) { $0 + $1.0 * $1.1 }
    return sum % 10 == 0
  }

  static func validSingaporeNRIC(_ value: String) -> Bool {
    let chars = Array(value.uppercased())
    guard chars.count == 9 else { return false }
    let prefix = chars[0]
    guard ["S", "T", "F", "G", "M"].contains(prefix) else { return false }
    let digits = chars[1..<8].compactMap(\.wholeNumberValue)
    guard digits.count == 7 else { return false }
    let weights = [2, 7, 6, 5, 4, 3, 2]
    var sum = zip(digits, weights).reduce(0) { $0 + $1.0 * $1.1 }
    if prefix == "T" || prefix == "G" {
      sum += 4
    } else if prefix == "M" {
      sum += 3
    }
    let r = sum % 11
    let expected: Character
    switch prefix {
    case "S", "T": expected = Array("JZIHGFEDCBA")[r]
    case "F", "G": expected = Array("XWUTRQPNMLK")[r]
    case "M": expected = Array("XWUTRQPNJLK")[r]
    default: return false
    }
    return chars[8] == expected
  }

  static func validUSTaxIDDigits(_ value: String) -> Bool {
    let digits = value.filter(\.isNumber)
    guard digits.count == 9, let area = Int(digits.prefix(3)),
      let group = Int(digits.dropFirst(3).prefix(2)),
      let serial = Int(digits.suffix(4)), serial != 0
    else { return false }
    // Valid SSN
    if area != 0 && area != 666 && area < 900 && group != 0 {
      return true
    }
    // Valid ITIN (9XX, group 50-65, 70-88, 90-92, 94-99)
    if (900...999).contains(area) {
      let validGroup =
        (50...65).contains(group) || (70...88).contains(group)
        || (90...92).contains(group) || (94...99).contains(group)
      if validGroup { return true }
    }
    return false
  }

  static func validKoreanRRN(_ value: String) -> Bool {
    let digits = value.compactMap(\.wholeNumberValue)
    guard digits.count == 13 else { return false }
    let month = digits[2] * 10 + digits[3]
    let day = digits[4] * 10 + digits[5]
    let maxDay: Int
    switch month {
    case 1, 3, 5, 7, 8, 10, 12: maxDay = 31
    case 4, 6, 9, 11: maxDay = 30
    case 2: maxDay = 29
    default: return false
    }
    guard (1...maxDay).contains(day), (1...8).contains(digits[6]) else { return false }
    let weights = [2, 3, 4, 5, 6, 7, 8, 9, 2, 3, 4, 5]
    let sum = zip(digits.prefix(12), weights).reduce(0) { $0 + $1.0 * $1.1 }
    if digits[6] <= 4 {
      return ((11 - (sum % 11)) % 10) == digits[12]
    }
    return ((13 - (sum % 11)) % 10) == digits[12]
  }

  static func validCanadaSIN(_ value: String) -> Bool {
    let digits = value.compactMap(\.wholeNumberValue)
    guard digits.count == 9, Set(digits).count > 1 else { return false }
    return passesLuhn(digits)
  }

  static func validJapanMyNumber(_ value: String) -> Bool {
    let digits = value.compactMap(\.wholeNumberValue)
    guard digits.count == 12, Set(digits).count > 1 else { return false }
    let weights = [6, 5, 4, 3, 2, 7, 6, 5, 4, 3, 2]
    let sum = zip(digits.prefix(11), weights).reduce(0) { $0 + $1.0 * $1.1 }
    let r = sum % 11
    let expected = r <= 1 ? 0 : (11 - r)
    return digits[11] == expected
  }

  static func validInternationalPhone(_ value: String) -> Bool {
    guard value.hasPrefix("+"), !value.contains(":") else { return false }
    let digits = value.filter(\.isNumber)
    guard (8...15).contains(digits.count) else { return false }
    let d1 = String(digits.prefix(1))
    let d2 = String(digits.prefix(2))
    let d3 = String(digits.prefix(3))
    let validCode =
      ituOneDigitCodes.contains(d1) || ituTwoDigitCodes.contains(d2)
      || ituThreeDigitCodes.contains(d3)
    guard validCode else { return false }
    if d1 == "1" { return digits.count == 11 }
    if d2 == "86" { return digits.count >= 11 && digits.count <= 13 }
    return true
  }

  static func validCard(_ s: String) -> Bool {
    // Reject mixed separators and unusual groupings
    let hasSpace = s.contains(" ")
    let hasHyphen = s.contains("-")
    if hasSpace && hasHyphen { return false }
    if hasSpace || hasHyphen {
      let sep: Character = hasSpace ? " " : "-"
      let groups = s.split(separator: sep, omittingEmptySubsequences: false).map(\.count)
      if groups.contains(0) { return false }
      let isStandardFour = groups.dropLast().allSatisfy { $0 == 4 } && (1...4).contains(groups.last ?? 0)
      let isAmex = groups == [4, 6, 5]
      let isAltStandard = groups == [4, 6, 4] || groups == [6, 13] || groups == [4, 4, 4, 7]
      guard isStandardFour || isAmex || isAltStandard else { return false }
    }

    let digits = s.compactMap(\.wholeNumberValue)
    guard (13...19).contains(digits.count), Set(digits).count > 1 else { return false }

    // Verify major card IIN prefixes
    let str = digits.map(String.init).joined()
    let p2 = Int(str.prefix(2)) ?? 0
    let p4 = Int(str.prefix(4)) ?? 0
    let count = digits.count
    let isVisa = digits[0] == 4 && [13, 16, 19].contains(count)
    let isMastercard = count == 16 && ((51...55).contains(p2) || (2221...2720).contains(p4))
    let isAmex = count == 15 && (p2 == 34 || p2 == 37)
    let isJCB = (16...19).contains(count) && (3528...3589).contains(p4)
    let isUnionPay = (16...19).contains(count) && p2 == 62
    let isDiscover =
      (16...19).contains(count)
      && (p4 == 6011 || p2 == 65 || (644...649).contains(Int(str.prefix(3)) ?? 0))
    guard isVisa || isMastercard || isAmex || isJCB || isUnionPay || isDiscover else {
      return false
    }
    return passesLuhn(digits)
  }

  static func validIP(_ value: String) -> Bool {
    var v4 = in_addr()
    var v6 = in6_addr()
    return inet_pton(AF_INET, value, &v4) == 1 || inet_pton(AF_INET6, value, &v6) == 1
  }

  // MARK: - Inline & Spatial Context Anchoring

  private static func isASCIIAlphaNum(_ c: Character) -> Bool {
    guard let ascii = c.asciiValue else { return false }
    return (ascii >= 48 && ascii <= 57) || (ascii >= 65 && ascii <= 90)
      || (ascii >= 97 && ascii <= 122)
  }

  private static func hasWordBoundary(in text: Substring, match: Range<String.Index>, keyword: String)
    -> Bool
  {
    if let first = keyword.first, isASCIIAlphaNum(first), match.lowerBound > text.startIndex {
      let prev = text[text.index(before: match.lowerBound)]
      if isASCIIAlphaNum(prev) { return false }
    }
    if let last = keyword.last, isASCIIAlphaNum(last), match.upperBound < text.endIndex {
      let next = text[match.upperBound]
      if isASCIIAlphaNum(next) { return false }
    }
    return true
  }

  private static func isValidInlineGap(_ gap: Substring) -> Bool {
    guard gap.count <= 24, !gap.contains("\n"), !gap.contains("\r") else { return false }
    // Reject gaps containing multi-digit values (prevents spillover across separate fields on same line)
    var consecutiveDigits = 0
    for ch in gap {
      if ch.isNumber {
        consecutiveDigits += 1
        if consecutiveDigits >= 3 { return false }
      } else {
        consecutiveDigits = 0
      }
    }
    let separators = CharacterSet(charactersIn: ":：#.-=/()[]（）·•, \t")
    let words = gap.components(separatedBy: separators).filter { !$0.isEmpty }
    guard words.count <= 2 else { return false }
    let blocked: Set<String> = [
      "order", "invoice", "ref", "tel", "phone", "mobile", "date", "amount", "price", "total",
      "订单", "订单号", "日期", "金额", "电话", "手机",
    ]
    for word in words {
      if word.count > 10 || blocked.contains(word.lowercased()) { return false }
    }
    return true
  }

  static func hasInlineAnchor(
    in text: String, before index: String.Index, scope: AnchorScope
  ) -> Bool {
    guard let keywords = anchorKeywords[scope], index > text.startIndex else { return false }
    let lookbackStart =
      text.index(index, offsetBy: -64, limitedBy: text.startIndex) ?? text.startIndex
    let prefix = text[lookbackStart..<index]
    for keyword in keywords {
      var searchEnd = prefix.endIndex
      while let range = prefix[..<searchEnd].range(
        of: keyword, options: [.caseInsensitive, .backwards])
      {
        if hasWordBoundary(in: prefix, match: range, keyword: keyword) {
          let gap = prefix[range.upperBound..<prefix.endIndex]
          if isValidInlineGap(gap) { return true }
        }
        searchEnd = range.lowerBound
      }
    }
    return false
  }

  static func labelMatchesAnchor(_ rawLabel: String, scope: AnchorScope) -> Bool {
    guard let keywords = anchorKeywords[scope] else { return false }
    let trimSet = CharacterSet.whitespacesAndNewlines.union(
      CharacterSet(charactersIn: ":：#.-=/()[]（）·•"))
    let cleaned = rawLabel.trimmingCharacters(in: trimSet)
    guard !cleaned.isEmpty else { return false }

    func matchesEnd(_ s: String) -> Bool {
      let sub = s[...]
      for keyword in keywords {
        if let range = sub.range(of: keyword, options: [.caseInsensitive, .backwards, .anchored]) {
          if hasWordBoundary(in: sub, match: range, keyword: keyword) { return true }
        }
      }
      return false
    }

    if matchesEnd(cleaned) { return true }
    // Allow trailing generic number suffixes like "No", "Number", "号", "番号"
    let suffixes = ["number", "num", "no", "号码", "號碼", "编号", "編號", "号", "號", "番号", "번호"]
    for suffix in suffixes {
      if cleaned.lowercased().hasSuffix(suffix) {
        let stripped = String(cleaned.dropLast(suffix.count)).trimmingCharacters(in: trimSet)
        if !stripped.isEmpty && matchesEnd(stripped) { return true }
      }
    }
    return false
  }

  private func spatialAnchorScopes(for targetIndex: Int, in textItems: [RecognizedItem]) -> Set<
    AnchorScope
  > {
    var activeScopes = [AnchorScope]()
    if enabled.contains(.passportTravel) { activeScopes.append(.passport) }
    if enabled.contains(.cnHkMoTwId) { activeScopes.append(.travelPermit) }
    if enabled.contains(.overseasNationalId) {
      activeScopes.append(contentsOf: [.usTaxId, .canadaSin, .japanMyNumber])
    }
    if enabled.contains(.driverLicenseResidence) { activeScopes.append(.driverLicense) }
    guard !activeScopes.isEmpty else { return [] }

    let target = textItems[targetIndex]
    var matched = Set<AnchorScope>()
    var leftNeighbors = [(Int, RecognizedItem)]()

    for (i, other) in textItems.enumerated() where i != targetIndex {
      let lineHeight = max(1, min(other.rect.height, target.rect.height))
      let maxHeight = max(other.rect.height, target.rect.height)

      // 1. Directly to the left on the same visual row
      let verticalCenterDiff = abs(other.rect.midY - target.rect.midY)
      let horizontalGap = target.rect.minX - other.rect.maxX
      let isLeftNeighbor =
        verticalCenterDiff <= maxHeight * 0.65 && horizontalGap >= -0.25 * lineHeight
        && horizontalGap <= 2.5 * lineHeight

      if isLeftNeighbor {
        leftNeighbors.append((i, other))
        for scope in activeScopes where !matched.contains(scope) {
          if Self.labelMatchesAnchor(other.value, scope: scope) {
            matched.insert(scope)
          }
        }
      }

      // 2. Directly above in a form-field layout (bottom-left coordinate system: above means larger Y)
      let verticalGap = other.rect.minY - target.rect.maxY
      let horizontalOverlap = min(other.rect.maxX, target.rect.maxX) - max(other.rect.minX, target.rect.minX)
      let isAboveNeighbor =
        horizontalOverlap > 0 && verticalGap >= -0.25 * lineHeight && verticalGap <= 1.5 * lineHeight

      if isAboveNeighbor {
        for scope in activeScopes where !matched.contains(scope) {
          if Self.labelMatchesAnchor(other.value, scope: scope) {
            matched.insert(scope)
          }
        }
      }
    }

    // Also combine up to 2 adjacent left boxes on the same row (e.g. ["Passport", "No."] left of ["K87654321"])
    if matched.count < activeScopes.count, let immediateLeft = leftNeighbors.max(by: { $0.1.rect.maxX < $1.1.rect.maxX }) {
      let anchorBox = immediateLeft.1
      let lineHeight = max(1, min(anchorBox.rect.height, target.rect.height))
      if let furtherLeft = textItems.enumerated().first(where: { idx, item in
        idx != targetIndex && idx != immediateLeft.0
          && abs(item.rect.midY - anchorBox.rect.midY) <= max(item.rect.height, anchorBox.rect.height) * 0.65
          && (anchorBox.rect.minX - item.rect.maxX) >= -0.25 * lineHeight
          && (anchorBox.rect.minX - item.rect.maxX) <= 2.0 * lineHeight
      }) {
        let combined = furtherLeft.element.value + " " + anchorBox.value
        for scope in activeScopes where !matched.contains(scope) {
          if Self.labelMatchesAnchor(combined, scope: scope) {
            matched.insert(scope)
          }
        }
      }
    }

    return matched
  }

  // MARK: - Core Matching

  private static func trimDriverLicenseRange(in s: String, range: Range<String.Index>) -> Range<
    String.Index
  >? {
    let raw = String(s[range])
    var components = raw.split(separator: " ", omittingEmptySubsequences: false)
    while let last = components.last, !last.contains(where: \.isNumber) {
      components.removeLast()
    }
    while let first = components.first, first.isEmpty {
      components.removeFirst()
    }
    guard !components.isEmpty else { return nil }
    let trimmed = components.joined(separator: " ").trimmingCharacters(
      in: CharacterSet(charactersIn: "- "))
    guard (6...20).contains(trimmed.count) else { return nil }
    let digits = trimmed.filter(\.isNumber)
    guard digits.count >= 4 else { return nil }
    // Reject calendar dates like 2026-12-15 or 20261215
    if digits.count == 8 && trimmed.allSatisfy({ $0.isNumber || $0 == "-" || $0 == " " })
      && isCalendarDateDigits(digits)
    {
      return nil
    }
    guard let sub = s[range].range(of: trimmed) else { return nil }
    return sub
  }

  func matches(_ s: String, anchoredScopes: Set<AnchorScope> = []) -> [(
    SensitiveCategory, Range<String.Index>
  )] {
    guard !s.isEmpty, !enabled.isEmpty else { return [] }
    let fullNSRange = NSRange(s.startIndex..., in: s)
    var result = [(SensitiveCategory, Range<String.Index>)]()

    func appendUnique(_ kind: SensitiveCategory, _ range: Range<String.Index>) {
      if result.contains(where: { $0.0 == kind && $0.1.lowerBound <= range.lowerBound && $0.1.upperBound >= range.upperBound }) {
        return
      }
      result.removeAll {
        $0.0 == kind && range.lowerBound <= $0.1.lowerBound && range.upperBound >= $0.1.upperBound
      }
      result.append((kind, range))
    }

    // 1. Passport & International Travel Documents
    if enabled.contains(.passportTravel) {
      var mrzRanges = [Range<String.Index>]()
      // Tier A: ICAO 9303 MRZ direct match
      for m in Self.mrzLineRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s) else { continue }
        let value = String(s[r])
        if Self.validMRZ(value) {
          mrzRanges.append(r)
          appendUnique(.passportTravel, r)
        }
      }
      // Also check full line stripped of stray OCR spaces for MRZ
      if mrzRanges.isEmpty {
        let stripped = s.replacingOccurrences(of: " ", with: "")
        if stripped != s, Self.validMRZ(stripped) {
          let trimmedRange = s.range(of: s.trimmingCharacters(in: .whitespaces)) ?? s.startIndex..<s.endIndex
          mrzRanges.append(trimmedRange)
          appendUnique(.passportTravel, trimmedRange)
        }
      }
      // Tier B: Context-anchored passport / visa numbers (value span only)
      for m in Self.passportTokenRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s) else { continue }
        if mrzRanges.contains(where: { $0.lowerBound <= r.lowerBound && $0.upperBound >= r.upperBound }) {
          continue
        }
        let token = String(s[r])
        guard Self.validPassportToken(token) else { continue }
        if anchoredScopes.contains(.passport)
          || Self.hasInlineAnchor(in: s, before: r.lowerBound, scope: .passport)
        {
          appendUnique(.passportTravel, r)
        }
      }
    }

    // 2. China, HK, Macau & Taiwan IDs
    if enabled.contains(.cnHkMoTwId) {
      for m in Self.cnIDRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s), Self.validID(String(s[r])) else { continue }
        appendUnique(.cnHkMoTwId, r)
      }
      for m in Self.hkidRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s), Self.validHKID(String(s[r])) else { continue }
        appendUnique(.cnHkMoTwId, r)
      }
      for m in Self.twIDRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s), Self.validTaiwanID(String(s[r])) else { continue }
        appendUnique(.cnHkMoTwId, r)
      }
      for m in Self.hmPermitDirectRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s) else { continue }
        appendUnique(.cnHkMoTwId, r)
      }
      for m in Self.permitAnchoredRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s) else { continue }
        let token = String(s[r])
        if token.count == 8, Self.isCalendarDateDigits(token) { continue }
        if anchoredScopes.contains(.travelPermit)
          || Self.hasInlineAnchor(in: s, before: r.lowerBound, scope: .travelPermit)
        {
          appendUnique(.cnHkMoTwId, r)
        }
      }
    }

    // 3. Overseas National & Tax IDs
    if enabled.contains(.overseasNationalId) {
      for m in Self.sgNricRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s), Self.validSingaporeNRIC(String(s[r])) else { continue }
        appendUnique(.overseasNationalId, r)
      }
      for m in Self.ukNinRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s) else { continue }
        appendUnique(.overseasNationalId, r)
      }
      for m in Self.usSsnHyphenRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s) else { continue }
        appendUnique(.overseasNationalId, r)
      }
      for m in Self.usItinHyphenRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s) else { continue }
        appendUnique(.overseasNationalId, r)
      }
      for m in Self.usTaxAnchoredRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s), Self.validUSTaxIDDigits(String(s[r])) else { continue }
        if anchoredScopes.contains(.usTaxId)
          || Self.hasInlineAnchor(in: s, before: r.lowerBound, scope: .usTaxId)
        {
          appendUnique(.overseasNationalId, r)
        }
      }
      for m in Self.krRrnRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s), Self.validKoreanRRN(String(s[r])) else { continue }
        appendUnique(.overseasNationalId, r)
      }
      for m in Self.caSinRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s), Self.validCanadaSIN(String(s[r])) else { continue }
        if anchoredScopes.contains(.canadaSin)
          || Self.hasInlineAnchor(in: s, before: r.lowerBound, scope: .canadaSin)
        {
          appendUnique(.overseasNationalId, r)
        }
      }
      for m in Self.jpMyNumberRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s), Self.validJapanMyNumber(String(s[r])) else { continue }
        if anchoredScopes.contains(.japanMyNumber)
          || Self.hasInlineAnchor(in: s, before: r.lowerBound, scope: .japanMyNumber)
        {
          appendUnique(.overseasNationalId, r)
        }
      }
    }

    // 4. Driver's Licenses & Residence Permits (Strictly Context-Anchored)
    if enabled.contains(.driverLicenseResidence) {
      for m in Self.driverLicenseTokenRegex.matches(in: s, range: fullNSRange) {
        guard let rawRange = Range(m.range, in: s),
          let r = Self.trimDriverLicenseRange(in: s, range: rawRange)
        else { continue }
        if anchoredScopes.contains(.driverLicense)
          || Self.hasInlineAnchor(in: s, before: r.lowerBound, scope: .driverLicense)
        {
          appendUnique(.driverLicenseResidence, r)
        }
      }
    }

    // 5. Mobile & International Phones
    if enabled.contains(.phoneInternational) {
      for m in Self.cnPhoneRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s) else { continue }
        appendUnique(.phoneInternational, r)
      }
      for m in Self.intlPhoneRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s), Self.validInternationalPhone(String(s[r])) else {
          continue
        }
        appendUnique(.phoneInternational, r)
      }
      for m in Self.usLocalPhoneRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s) else { continue }
        appendUnique(.phoneInternational, r)
      }
    }

    // 6. Email Addresses
    if enabled.contains(.email) {
      for m in Self.emailRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s) else { continue }
        appendUnique(.email, r)
      }
    }

    // 7. Bank & Credit Cards
    if enabled.contains(.bankCreditCard) {
      for m in Self.cardRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s), Self.validCard(String(s[r])) else { continue }
        appendUnique(.bankCreditCard, r)
      }
    }

    // 8. Secrets, API Keys & Tokens
    if enabled.contains(.secretToken) {
      for m in Self.secretRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s) else { continue }
        appendUnique(.secretToken, r)
      }
    }

    // 9. IP Addresses
    if enabled.contains(.ipAddress) {
      for m in Self.ipRegex.matches(in: s, range: fullNSRange) {
        guard let r = Range(m.range, in: s), Self.validIP(String(s[r])) else { continue }
        appendUnique(.ipAddress, r)
      }
    }

    return result
  }

  /// Vision may split a grouped number, an address, or a label and its value
  /// into adjacent observations. Require a match to cross both end boxes and
  /// reject gaps between rows or distant columns.
  private func fragmented(_ items: [RecognizedItem]) -> [CGRect] {
    let text = items.filter { $0.kind == .text && !$0.value.isEmpty }
    var rects = [CGRect]()
    for i in text.indices {
      if Task.isCancelled { return [] }
      var box = text[i].rect
      let first = text[i].value.precomposedStringWithCompatibilityMapping
      var spaced = first
      var compact = first
      var matched: CGRect?
      var joinsPunctuation = true
      for j in text.indices.dropFirst(i + 1).prefix(7) {
        let previous = text[j - 1].rect
        let next = text[j].rect
        let height = min(previous.height, next.height, text[i].rect.height)
        let gap = next.minX - previous.maxX
        guard height > 0, gap >= -0.2 * height, gap <= 1.8 * height,
          abs(text[i].rect.midY - next.midY) < height * 0.5,
          spaced.utf8.count < 256
        else { break }
        let last = text[j].value.precomposedStringWithCompatibilityMapping
        box = box.union(next)
        spaced += " " + last
        let punctuation = "@.:"
        joinsPunctuation =
          joinsPunctuation
          && (punctuation.contains(compact.last ?? " ") || punctuation.contains(last.first ?? " "))
        compact += last
        func spans(_ s: String) -> Bool {
          let end = s.utf8.index(s.utf8.startIndex, offsetBy: first.utf8.count)
          let start = s.utf8.index(s.utf8.endIndex, offsetBy: -last.utf8.count)
          return matches(s).contains { _, range in
            range.lowerBound < end && range.upperBound > start
          }
        }
        if spans(spaced) || (joinsPunctuation && spans(compact)) {
          matched = box
        }
      }
      if let matched, !rects.contains(where: { $0.contains(matched) }) { rects.append(matched) }
    }
    return rects
  }

  func masks(in result: RecognitionResult, region: CGRect) -> [Annotation] {
    guard !enabled.isEmpty else { return [] }
    var rects = [CGRect]()
    func add(_ rect: CGRect) {
      let pad = max(3, ceil(rect.height * 0.15))
      let padded = rect.offsetBy(dx: region.minX, dy: region.minY).insetBy(dx: -pad, dy: -pad)
        .integral.intersection(region)
      if !padded.isEmpty && !rects.contains(where: { $0.contains(padded) }) { rects.append(padded) }
    }
    for rect in fragmented(result.items) { add(rect) }
    let textItems = result.items.filter { $0.kind == .text && !$0.value.isEmpty }
    var textIndex = 0
    for item in result.items {
      if Task.isCancelled { return [] }
      var candidates = [CGRect]()
      if item.kind == .barcode {
        if enabled.contains(item.isQR ? .qrCode : .barcode) { candidates.append(item.rect) }
      } else if !item.value.isEmpty {
        let anchors = spatialAnchorScopes(for: textIndex, in: textItems)
        textIndex += 1
        let direct = matches(item.value, anchoredScopes: anchors)
        if !direct.isEmpty {
          for (_, range) in direct { candidates.append(item.bounds(of: range)) }
        } else {
          let normalized = item.value.precomposedStringWithCompatibilityMapping
          if !normalized.utf8.elementsEqual(item.value.utf8),
            !matches(normalized, anchoredScopes: anchors).isEmpty
          {
            // Unicode compatibility folding (e.g., full-width digits) may change string indices.
            candidates.append(item.rect)
          }
        }
      }
      for rect in candidates where !rect.isEmpty { add(rect) }
    }
    return rects.map {
      Annotation(tool: .redact, points: [$0.origin, CGPoint(x: $0.maxX, y: $0.maxY)])
    }
  }
}

extension RecognitionService {
  func detect(_ image: CGImage, in region: CGRect, using detector: SensitiveDetector) async throws
    -> [Annotation]
  {
    guard !detector.enabled.isEmpty else { return [] }
    let result = try await recognize(
      image, codes: !detector.enabled.isDisjoint(with: [.qrCode, .barcode]), locations: true)
    try Task.checkCancellation()
    return detector.masks(in: result, region: region)
  }
}

extension Editor {
  func maskSensitive() {
    guard let r = selection?.integral.intersection(full), let img = crop(), maskTask == nil else {
      return
    }
    let detector = SensitiveDetector()
    RecognitionPanel.shared.close()
    maskInfo = tr("正在检测…  Esc 取消", "正在偵測…  Esc 取消", "Scanning…  Esc cancels")
    needsDisplay = true
    maskTask = Task { @MainActor [weak self] in
      do {
        let masks = try await RecognitionService.shared.detect(img, in: r, using: detector)
        try Task.checkCancellation()
        guard let self else { return }
        if !masks.isEmpty {
          session.checkpoint()
          marks += masks
          tool = .move
          session.selected = []
        }
        maskInfo =
          masks.isEmpty
          ? tr("未找到新匹配，请检查是否有遗漏", "未找到新符合項目，請檢查是否有遺漏", "No new matches. Check for missed areas.")
          : reviewLabel()
        maskTask = nil
        needsDisplay = true
      } catch {
        guard let self, !Task.isCancelled else { return }
        maskTask = nil
        maskInfo = tr("检测失败，请手动检查", "偵測失敗，請手動檢查", "Scan failed. Check manually.")
        needsDisplay = true
      }
    }
  }
  var masksInSelection: [Annotation] {
    marks.filter {
      $0.tool == .redact && !$0.box.isEmpty
        && $0.renderBounds(session.document.scale).intersects(selection ?? full)
    }
  }
  func reviewLabel() -> String {
    let masks = masksInSelection
    if masks.isEmpty {
      return tr("已无实心遮挡，请检查后再输出", "已無實心遮蔽，請檢查後再輸出", "No masks remain. Review before sharing.")
    }
    if let index = masks.firstIndex(where: { session.selected.contains($0.id) }) {
      return tr(
        "遮挡 \(index+1) / \(masks.count) · Tab 下一处 · 拖动边缘调整",
        "遮蔽 \(index+1) / \(masks.count) · Tab 下一處 · 拖曳邊緣調整",
        "Mask \(index+1) / \(masks.count) · Tab for next · Drag edges to adjust")
    }
    return tr(
      "已遮挡 \(masks.count) 处 · Tab 逐项检查，请补充遗漏",
      "已遮蔽 \(masks.count) 處 · Tab 逐項檢查，請補充遺漏",
      "\(masks.count) masked · Tab to review · Check for missed areas")
  }
  func reviewMask(backwards: Bool) -> Bool {
    let list = masksInSelection
    guard !list.isEmpty, draft == nil, moving == nil, initial == nil else { return false }
    let index = list.firstIndex(where: { session.selected.contains($0.id) }) ?? (backwards ? 0 : -1)
    let mark = list[(index + (backwards ? -1 : 1) + list.count) % list.count]
    session.selected = [mark.id]
    tool = .move
    if var canvas, !canvas.visiblePixels.contains(mark.renderBounds(session.document.scale)) {
      canvas.origin = CGPoint(
        x: canvas.viewport.midX - mark.box.midX / canvas.scale,
        y: canvas.viewport.midY - mark.box.midY / canvas.scale)
      canvas.clamp()
      self.canvas = canvas
    }
    maskInfo = reviewLabel()
    needsDisplay = true
    return true
  }
  var maskMessage: String? {
    var message = maskInfo
    if maskTask == nil && (styleTool == .blur || styleTool == .mosaic) {
      message = tr(
        "敏感信息请使用黑色遮挡。模糊和马赛克仅改变外观。",
        "敏感資訊請使用黑色遮蔽。模糊和馬賽克僅為視覺效果。",
        "Use solid black for sensitive data. Blur and mosaic are visual effects.")
    }
    return message
  }
  func drawMaskInfo() {
    guard canvas == nil, let maskInfo = maskMessage else { return }
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white,
    ]
    let width = ceil(maskInfo.size(withAttributes: attrs).width) + 22
    let rect = CGRect(
      x: bounds.midX - width / 2, y: bar.midY > bounds.midY ? 20 : bounds.maxY - 52, width: width,
      height: 32)
    NSColor(white: 0.13, alpha: 0.96).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
    maskInfo.draw(at: CGPoint(x: rect.minX + 11, y: rect.minY + 8), withAttributes: attrs)
  }
  var masked: Bool { marks.contains { $0.tool == .redact && !$0.box.isEmpty } }
  func approveReplacement(_ prompt: @MainActor (String, String, String) -> Bool) -> Bool {
    guard masked, sourcePin != nil || sourceID != nil else { return true }
    return prompt(
      tr("永久替换原记录？", "永久取代原記錄？", "Permanently replace the source?"),
      tr(
        "原记录和关联贴图将替换为已遮挡的成图。其他应用或已导出的副本不会改变。",
        "原記錄與關聯貼圖將取代為已遮蔽的成圖。其他 App 或已匯出的副本不會變更。",
        "The source and linked pins will be replaced with the masked image. Copies already exported or in other apps stay unchanged."
      ),
      tr("替换", "取代", "Replace"))
  }
}

extension Editor {
  /// A confirmed replacement is irreversible even if a later handoff fails.
  /// Detach recovery copies before awaiting the database so a queued session
  /// write, quit or restart cannot bring back the old pixels.
  func replaceSources(
    with image: CGImage, display: NSImage, snapshot: EditableSnapshot?,
    limit: Int, store: Store = .shared
  ) async throws -> String? {
    RecognitionPanel.shared.close()
    let manager = app.pinManager
    let old = sourceID
    let pins = manager.items.filter { $0 === sourcePin || (old != nil && $0.sourceID == old) }
    manager.redacting.formUnion(pins.map(\.id))
    defer {
      manager.redacting.subtract(pins.map(\.id))
      manager.saveSession()
    }
    if let archive = manager.archive {
      for pin in pins {
        pin.needsArchiveImage = true
        try manager.disk.sync { try archive.remove(pin.id) }
      }
    }
    var revision: String?
    if let old {
      revision = try await store.replace(old, with: image, snapshot: snapshot)
    }
    if revision == nil, limit > 0 {
      let id = UUID().uuidString.lowercased()
      try await store.add(image, limit: limit, id: id, snapshot: snapshot)
      revision = id
    }
    for pin in pins {
      pin.card = nil
      pin.thumbnailFrame = nil
      pin.transform = PinTransform()
      pin.image = display
      pin.sourceID = revision
      let width = pin.bounds.width
      pin.resize(
        CGSize(width: width, height: width * display.size.height / max(1, display.size.width)))
      if let w = pin.window {
        w.setFrame(
          PinState.fit(w.frame, within: NSScreen.screens.map(\.visibleFrame)), display: true)
      }
    }
    // Replace the editor's own undo roots too. In particular, a failed
    // external open must never leave an undoable mask behind.
    let scale = session.document.scale
    session.document = ImageDocument(source: image, scale: scale, selection: image.pixelBounds)
    session.selected.removeAll()
    session.draft = nil
    session.undo.removeAll()
    session.redo.removeAll()
    moving = nil
    original = nil
    board = .original
    frameStyle = .plain
    maskInfo = nil
    sourceID = revision
    canvas = Canvas(image: image.pixelBounds.size, frame: bounds, scale: scale)
    choices = [image.pixelBounds]
    candidate = 0
    needsDisplay = true
    NotificationCenter.default.post(name: .shotsChanged, object: nil)
    return revision
  }
}

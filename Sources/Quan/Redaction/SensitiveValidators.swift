import Darwin
import Foundation

extension SensitiveDetector {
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
      // OCR can omit spaces between adjacent four-digit groups. Keep the issuer
      // and Luhn checks below, and still reject separators off a group boundary.
      let mergedGroups =
        hasSpace && groups.reduce(0, +) == 16 && groups.allSatisfy { $0.isMultiple(of: 4) }
      let isAmex = groups == [4, 6, 5]
      let isAltStandard = groups == [4, 6, 4] || groups == [6, 13] || groups == [4, 4, 4, 7]
      guard isStandardFour || mergedGroups || isAmex || isAltStandard else { return false }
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

}

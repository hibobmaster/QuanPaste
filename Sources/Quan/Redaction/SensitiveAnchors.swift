import AppKit

extension SensitiveDetector {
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
    // Allow trailing generic number suffixes (such as "No" or "Number") across supported scripts.
    let suffixes = ["number", "num", "no", "号码", "號碼", "编号", "編號", "号", "號", "番号", "번호"]
    for suffix in suffixes {
      if cleaned.lowercased().hasSuffix(suffix) {
        let stripped = String(cleaned.dropLast(suffix.count)).trimmingCharacters(in: trimSet)
        if !stripped.isEmpty && matchesEnd(stripped) { return true }
      }
    }
    return false
  }

  func spatialAnchorScopes(for targetIndex: Int, in textItems: [RecognizedItem]) -> Set<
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
    if matched.count < activeScopes.count,
      let immediateLeft = leftNeighbors.max(by: { $0.1.rect.maxX < $1.1.rect.maxX })
    {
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

}

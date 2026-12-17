import AppKit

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
    pattern: #"(?i)[\w.%+\-]+\h?@\h?[\w.\-]+\h?\.\h?[a-z]{2,63}"#)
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

  // Multilingual OCR can read the final d in "password" as a, or o as 0, and
  // CJK text often precedes ASCII keywords without a space (where \b fails).
  // Require an explicit assignment separator for ambiguous variants and keep
  // the original text intact so Vision's bounding boxes use the same indices.
  private static let secretRegex = try! NSRegularExpression(
    pattern:
      #"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----|(?i)(?<![a-z0-9_])(?:sk-[a-z0-9_\-]{12,}|gh[pousr]_[a-z0-9_]{16,}|github_pat_[a-z0-9_]{16,}|AKIA[A-Z0-9]{16}|AIza[\w\-]{20,}|xox[baprs]-[\w\-]{10,}|eyJ[\w\-]+\.[\w\-]+\.[\w\-]+)"#
      + #"|(?:(?:(?<![a-z0-9_])(?:api[ _-]?key|password|secret|token|bearer)|密码|密钥)(?:\s*[:=：]\s*|\s+)"#
      + #"|(?<![a-z0-9_])(?:passw0rd|passw[o0]ra)\h*[:=：]\h*)["']?[^\s"']{6,}"#
  )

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
      if result.contains(where: {
        $0.0 == kind && $0.1.lowerBound <= range.lowerBound && $0.1.upperBound >= range.upperBound
      }) {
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

import AppKit
import XCTest

@testable import Quan

final class RedactionTests: XCTestCase {
  func testPatternsAndOptOut() {
    let cases: [(SensitiveCategory, String, String)] = [
      (.email, "qa@example.test", "qa@example"),
      (.phoneInternational, "+86 138 0013 8000", "123456"),
      (.cnHkMoTwId, "11010519491231002X", "110105194912310025"),
      (.bankCreditCard, "4111 1111 1111 1111", "4111 1111 1111 1112"),
      (.ipAddress, "192.0.2.1", "256.0.2.1"),
      (.ipAddress, "2001:db8::1", "12:24:00"),
      (.secretToken, "password: example-only", "version: 1.0"),
    ]
    for (kind, yes, no) in cases {
      let detector = SensitiveDetector(enabled: [kind])
      XCTAssertEqual(detector.matches(yes).count, 1, kind.rawValue)
      XCTAssertTrue(detector.matches(no).isEmpty, kind.rawValue)
      XCTAssertTrue(SensitiveDetector(enabled: []).matches(yes).isEmpty)
    }
    XCTAssertFalse(SensitiveDetector.validID("11010519990230002X"))
  }
  func testAdjacentObservations() {
    let region = CGRect(x: 100, y: 300, width: 1200, height: 160)
    let cases: [(SensitiveCategory, [String])] = [
      (.phoneInternational, ["+86", "138", "0013", "8000"]),
      (.email, ["qa@", "example", ".test"]),
      (.cnHkMoTwId, ["110105", "19491231", "002X"]),
      (.bankCreditCard, ["4111", "1111", "1111", "1111"]),
      (.ipAddress, ["192.", "0.2.", "123"]),
      (.secretToken, ["密码：", "sample-only"]),
      (.secretToken, ["passwora:", "sample-only"]),
    ]
    for (kind, parts) in cases {
      var x: CGFloat = 0
      var items = parts.enumerated().map { i, s in
        let r = CGRect(x: x, y: CGFloat(40 + i % 2), width: CGFloat(s.count) * 10, height: 20)
        x = r.maxX + 12
        return RecognizedItem(kind: .text, value: s, rect: r)
      }
      let detector = SensitiveDetector(enabled: [kind])
      let masks = detector.masks(in: .init(items: items), region: region)
      XCTAssertEqual(masks.count, 1, kind.rawValue)
      for item in items {
        XCTAssertTrue(
          masks.contains { $0.box.contains(item.rect.offsetBy(dx: 100, dy: 300)) }, kind.rawValue)
      }
      items[0] = RecognizedItem(
        kind: .text, value: parts[0], rect: items[0].rect.offsetBy(dx: 0, dy: 60))
      let separate = detector.masks(in: .init(items: items), region: region)
      XCTAssertFalse(separate.contains { $0.box.height > 45 }, kind.rawValue)
      XCTAssertTrue(
        SensitiveDetector(enabled: []).masks(in: .init(items: items), region: region).isEmpty)
    }
  }
  func testAdjacentLabelsAreNotMergedIntoEmail() {
    let rows = ["Label", "qa@example.test", "Other"].enumerated().map {
      RecognizedItem(
        kind: .text, value: $0.element,
        rect: CGRect(x: 110 * $0.offset, y: 0, width: 100, height: 20))
    }
    let masks = SensitiveDetector(enabled: [.email]).masks(
      in: .init(items: rows), region: CGRect(x: 0, y: 0, width: 400, height: 100))
    XCTAssertEqual(masks.count, 1)
    XCTAssertEqual(masks.first?.box.midX, 160)
    XCTAssertLessThan(masks.first?.box.width ?? .infinity, 120)
  }
  func testOCRSpacingInSensitiveText() throws {
    let cards = SensitiveDetector(enabled: [.bankCreditCard])
    XCTAssertEqual(cards.matches("4111 11111111 1111").count, 1)
    XCTAssertTrue(cards.matches("4111 11111111 1112").isEmpty)
    XCTAssertTrue(cards.matches("411 111111111 1111").isEmpty)
    let emails = SensitiveDetector(enabled: [.email])
    let line = "Contact qa @ example. test today"
    let hit = try XCTUnwrap(emails.matches(line).first)
    XCTAssertEqual(String(line[hit.1]), "qa @ example. test")
    XCTAssertTrue(emails.matches("qa@\nexample.test").isEmpty)
  }
  func testOCRPasswordLabelRequiresExplicitSeparatorForAmbiguousLetters() throws {
    let detector = SensitiveDetector(enabled: [.secretToken])
    for field in [
      "passwora: sample-only", "Passw0rd = example123", "PASSWORA：example123",
      "passw0ra: example123",
    ] {
      let line = "Account • \(field) (test)"
      let hits = detector.matches(line)
      XCTAssertEqual(hits.count, 1, field)
      let hit = try XCTUnwrap(hits.first)
      XCTAssertEqual(String(line[hit.1]), field)
      XCTAssertTrue(SensitiveDetector(enabled: [.email]).matches(line).isEmpty)
    }
    for (line, expected) in [
      ("默认passwora: sample-only", "passwora: sample-only"),
      ("密码Password: sample-only", "Password: sample-only"),
      ("密钥sk-proj-abcdefghijkl123456", "sk-proj-abcdefghijkl123456"),
    ] {
      let hits = detector.matches(line)
      XCTAssertEqual(hits.count, 1, line)
      let hit = try XCTUnwrap(hits.first)
      XCTAssertEqual(String(line[hit.1]), expected, line)
    }
    for text in [
      "passwora example123", "bypasswora: example123", "BYPASSWORA: example123",
      "user_passwora: example123", "123passwora: example123", "passwora: short",
      "passwora :short", "passwork: example123", "TASK-proj-abcdefghijkl123456",
    ] {
      XCTAssertTrue(detector.matches(text).isEmpty, text)
    }
    XCTAssertEqual(detector.matches("password example123").count, 1)
  }
  func testPunctuationAndFalsePositives() throws {
    let detector = SensitiveDetector(enabled: [.ipAddress, .secretToken])
    for s in ["::ffff:192.0.2.128", "192.0.2.128", "2001:db8:0:0:0:0:2:1"] {
      let text = "host [\(s)]"
      let match = try XCTUnwrap(detector.matches(text).first)
      XCTAssertEqual(String(text[match.1]), s)
    }
    XCTAssertFalse(detector.matches("test 203.0.113.24.").isEmpty)
    XCTAssertTrue(detector.matches("tokenization techniques").isEmpty)
    XCTAssertTrue(detector.matches("203.0.113.24.5").isEmpty)
    XCTAssertTrue(detector.matches("v1.2.3.4").isEmpty)
  }
  func testMaskAlwaysOpaqueAndLast() throws {
    let c = RenderPipeline.bitmap(160, 160)!
    c.setFillColor(CGColor.white)
    c.fill(CGRect(x: 0, y: 0, width: 160, height: 160))
    let p = CGPoint(x: 30, y: 30)
    let q = CGPoint(x: 100, y: 100)
    let mask = Annotation(tool: .redact, points: [p, q], style: AnnotationStyle(opacity: 0.01))
    let overlay = Annotation(
      tool: .rectangle, points: [p, q], style: AnnotationStyle(filled: true))
    let session = EditorSession(
      ImageDocument(source: c.makeImage()!, annotations: [mask, overlay]))
    let result = NSBitmapImageRep(cgImage: session.rendered()!)
    let pixel = try XCTUnwrap(result.colorAt(x: 75, y: 85))
    XCTAssertEqual(pixel.alphaComponent, 1)
    XCTAssertEqual(pixel.redComponent, 0)
  }
  func testTranslatedBarcodeAndText() {
    let box = CGRect(x: 10, y: 15, width: 80, height: 18)
    let code = CGRect(x: 110, y: 15, width: 40, height: 40)
    let region = CGRect(x: 230, y: 380, width: 180, height: 60)
    let result = RecognitionResult(items: [
      RecognizedItem(kind: .text, value: "qa@example.test", rect: box),
      RecognizedItem(kind: .barcode, value: "", rect: code),
    ])
    let marks = SensitiveDetector(enabled: [.email, .barcode]).masks(in: result, region: region)
    XCTAssertEqual(marks.count, 2)
    XCTAssertTrue(marks[0].box.contains(box.offsetBy(dx: 230, dy: 380)))
    XCTAssertTrue(region.contains(marks[1].box))
  }

  func testPassportMRZAndContextAnchoredNumbers() throws {
    let detector = SensitiveDetector(enabled: [.passportTravel])

    // Tier A: ICAO 9303 TD3 two-line MRZ block
    let mrzLine1 = "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<"
    let mrzLine2 = "L898902C36UTO7408122F1204159ZE184226B<<<<<10"
    let m1 = try XCTUnwrap(detector.matches(mrzLine1).first)
    XCTAssertEqual(String(mrzLine1[m1.1]), mrzLine1)
    let m2 = try XCTUnwrap(detector.matches(mrzLine2).first)
    XCTAssertEqual(String(mrzLine2[m2.1]), mrzLine2)

    // Tier B: Inline context-anchored passport numbers (value only, never label)
    let inlineCases: [(String, String)] = [
      ("Passport No: E12345678", "E12345678"),
      ("护照号：EJ1234567", "EJ1234567"),
      ("Passport: 543219876", "543219876"),
      ("Visa No. V9876543", "V9876543"),
    ]
    for (line, expectedValue) in inlineCases {
      let hits = detector.matches(line)
      XCTAssertEqual(hits.count, 1, line)
      let matchedText = String(line[hits[0].1])
      XCTAssertEqual(matchedText, expectedValue, line)
      XCTAssertFalse(matchedText.contains("Passport"), line)
      XCTAssertFalse(matchedText.contains("护照"), line)
    }

    // Inline sub-span mask must NOT cover the "Passport No:" prefix
    let region = CGRect(x: 0, y: 0, width: 400, height: 100)
    let inlineItem = RecognizedItem(
      kind: .text, value: "Passport No: E12345678", rect: CGRect(x: 10, y: 20, width: 220, height: 20))
    let inlineMasks = detector.masks(in: .init(items: [inlineItem]), region: region)
    XCTAssertEqual(inlineMasks.count, 1)
    XCTAssertGreaterThan(inlineMasks[0].box.minX, 100, "Label 'Passport No:' should not be masked")

    // Tier B: Two-box spatial neighbor layout (Left -> Right)
    let labelBox = RecognizedItem(
      kind: .text, value: "Passport No.", rect: CGRect(x: 20, y: 40, width: 110, height: 20))
    let valueBox = RecognizedItem(
      kind: .text, value: "K87654321", rect: CGRect(x: 150, y: 40, width: 90, height: 20))
    let spatialLeftMasks = detector.masks(
      in: .init(items: [labelBox, valueBox]), region: region)
    XCTAssertEqual(spatialLeftMasks.count, 1)
    XCTAssertTrue(spatialLeftMasks[0].box.contains(valueBox.rect))
    XCTAssertFalse(spatialLeftMasks[0].box.intersects(labelBox.rect))

    // Tier B: Two-box spatial neighbor layout (Above -> Below in bottom-left coordinates)
    let aboveLabel = RecognizedItem(
      kind: .text, value: "Passport No.", rect: CGRect(x: 20, y: 68, width: 110, height: 18))
    let belowValue = RecognizedItem(
      kind: .text, value: "K87654321", rect: CGRect(x: 20, y: 40, width: 95, height: 20))
    let spatialAboveMasks = detector.masks(
      in: .init(items: [aboveLabel, belowValue]), region: region)
    XCTAssertEqual(spatialAboveMasks.count, 1)
    XCTAssertTrue(spatialAboveMasks[0].box.contains(belowValue.rect))
    XCTAssertFalse(spatialAboveMasks[0].box.contains(aboveLabel.rect))
  }

  func testChinaHKMacauTaiwanIDs() throws {
    let detector = SensitiveDetector(enabled: [.cnHkMoTwId])
    let samples: [(String, String)] = [
      ("ID 11010519491231002X end", "11010519491231002X"),
      ("HKID: A123456(3)", "A123456(3)"),
      ("Taiwan A123456789 ok", "A123456789"),
      ("Permit H1234567890 ok", "H1234567890"),
      ("回乡证：H12345678", "H12345678"),
      ("台胞证：12345678", "12345678"),
    ]
    for (input, expected) in samples {
      let hits = detector.matches(input)
      XCTAssertEqual(hits.count, 1, input)
      XCTAssertEqual(String(input[hits[0].1]), expected, input)
    }
  }

  func testOverseasNationalAndTaxIDs() throws {
    let detector = SensitiveDetector(enabled: [.overseasNationalId])
    let samples: [(String, String)] = [
      ("NRIC S1234567D", "S1234567D"),
      ("FIN G1234567X", "G1234567X"),
      ("NIN QQ 12 34 56 C", "QQ 12 34 56 C"),
      ("SSN 123-45-6789", "123-45-6789"),
      ("ITIN 912-75-4321", "912-75-4321"),
      ("SSN: 123456789", "123456789"),
      ("RRN 900101-1234568", "900101-1234568"),
      ("SIN: 046 454 286", "046 454 286"),
      ("マイナンバー：1234 5678 9018", "1234 5678 9018"),
    ]
    for (input, expected) in samples {
      let hits = detector.matches(input)
      XCTAssertEqual(hits.count, 1, input)
      XCTAssertEqual(String(input[hits[0].1]), expected, input)
    }
  }

  func testDriverLicenseAndResidencePermits() throws {
    let detector = SensitiveDetector(enabled: [.driverLicenseResidence])
    let samples: [(String, String)] = [
      ("DL: D123-4567-8901", "D123-4567-8901"),
      ("驾驶证号 310101199001011234", "310101199001011234"),
      ("Residence Permit: RP9823412", "RP9823412"),
    ]
    for (input, expected) in samples {
      let hits = detector.matches(input)
      XCTAssertEqual(hits.count, 1, input)
      XCTAssertEqual(String(input[hits[0].1]), expected, input)
    }
  }

  func testInternationalPhonesAndGlobalCards() throws {
    let phoneDetector = SensitiveDetector(enabled: [.phoneInternational])
    let phones = [
      "+1 (415) 555-2671",
      "+65 9123 4567",
      "+44 7911 123456",
      "+852 9123 4567",
      "+86 138 0013 8000",
    ]
    for phone in phones {
      let hits = phoneDetector.matches("Call \(phone) now")
      XCTAssertEqual(hits.count, 1, phone)
      XCTAssertEqual(String("Call \(phone) now"[hits[0].1]), phone, phone)
    }

    let cardDetector = SensitiveDetector(enabled: [.bankCreditCard])
    let cards = [
      "4111 1111 1111 1111",  // Visa 16
      "5500 0000 0000 0004",  // Mastercard 16
      "3782 822463 10005",  // Amex 15
      "6222 0202 0001 2345 670",  // UnionPay 19
    ]
    for card in cards {
      let hits = cardDetector.matches("Card: \(card)")
      XCTAssertEqual(hits.count, 1, card)
      XCTAssertEqual(String("Card: \(card)"[hits[0].1]), card, card)
    }

    let secretDetector = SensitiveDetector(enabled: [.secretToken])
    XCTAssertEqual(secretDetector.matches("-----BEGIN RSA PRIVATE KEY-----").count, 1)
    XCTAssertEqual(secretDetector.matches("sk-proj-abcdefghijkl123456").count, 1)
    XCTAssertEqual(secretDetector.matches("AKIAIOSFODNN7EXAMPLE").count, 1)
  }

  func testFalsePositiveGuards() {
    let allEnabled = SensitiveDetector(enabled: Set(SensitiveCategory.allCases))

    // Invalid check digits must NOT redact
    let invalidChecksums = [
      "110105194912310025",  // Invalid Mainland China ID check digit
      "99010519491231002X",  // Invalid China province prefix
      "A123456(4)",  // Invalid HKID check digit
      "A123456788",  // Invalid Taiwan ID check digit
      "S1234567A",  // Invalid Singapore NRIC check letter
      "G1234567Z",  // Invalid Singapore FIN check letter
      "900101-1234567",  // Invalid Korean RRN check digit
      "4111 1111 1111 1112",  // Non-Luhn 16-digit number
      "5500 0000 0000 0005",  // Non-Luhn Mastercard
      "BG 12 34 56 C",  // Forbidden UK NIN prefix
      "SIN: 046 454 287",  // Non-Luhn Canada SIN
      "マイナンバー：1234 5678 9017",  // Invalid Japan My Number check digit
    ]
    for sample in invalidChecksums {
      XCTAssertTrue(allEnabled.matches(sample).isEmpty, "Unexpected match for \(sample)")
    }

    // Bare order numbers, dimensions, timestamps, semantic versions, invalid SSNs
    let nonSensitiveSamples = [
      "Order #2026121501",
      "2560x1440",
      "2026-12-15T20:31:51+08:00",
      "v1.2.3.4",
      "000-12-3456",
      "666-12-3456",
      "123-00-4567",
      "Passport 20261215",
    ]
    for sample in nonSensitiveSamples {
      XCTAssertTrue(allEnabled.matches(sample).isEmpty, "Unexpected match for \(sample)")
    }
  }
  func testSourceAndThumbnailReplaced() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = Store(url)
    let c = RenderPipeline.bitmap(320, 240)!
    c.setFillColor(CGColor.white)
    c.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
    let old = UUID().uuidString.lowercased()
    try await store.add(c.makeImage()!, limit: 10, id: old)
    c.setFillColor(CGColor.black)
    c.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
    let id = try await store.replace(old, with: c.makeImage()!)
    let fresh = try XCTUnwrap(id)
    let ids = try await store.ids()
    XCTAssertEqual(ids, [fresh])
    for thumb in [true, false] {
      let original = try await store.file(old, thumb)
      XCTAssertFalse(FileManager.default.fileExists(atPath: original.path))
      let result = try await store.load(fresh, thumb)
      let pixel = NSBitmapImageRep(cgImage: result).colorAt(x: 80, y: 80)!
      XCTAssertLessThan(pixel.redComponent, 0.05)
    }
  }
}

extension RedactionTests {
  @MainActor func testCancelAndReplaceLinkedPinsWithQueuedRecoveryWrites() async throws {
    _ = NSApplication.shared
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = Store(root)
    let archive = PinArchive(directory: root.appendingPathComponent("pins"))
    let env = AppEnvironment.current
    let app = env.agent
    let actionPasteboard = env.pasteboard
    let manager = app.pinManager
    XCTAssertNil(manager.archive)
    manager.enableRestoration(true, archive: archive)
    let c = try XCTUnwrap(RenderPipeline.bitmap(200, 100))
    c.setFillColor(CGColor.white)
    c.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
    let source = try XCTUnwrap(c.makeImage())
    let id = UUID().uuidString.lowercased()
    try await store.add(source, limit: 2, id: id)
    try await store.index(id, text: "old synthetic marker")
    let display = NSImage(cgImage: source, size: .zero)
    let pins = [app.pin(display), app.pin(display), app.pin(display)]
    defer {
      pins.forEach { $0.closePin() }
      manager.enableRestoration(false, archive: archive)
      try? FileManager.default.removeItem(at: root)
    }
    for pin in pins.prefix(2) {
      pin.sourceID = id
      pin.transform.effect = .invert
    }
    manager.saveSession()
    let document = ImageDocument(source: source)
    let e = Editor(source, CGRect(x: 0, y: 0, width: 800, height: 600), false, document: document)
    e.sourcePin = pins[0]
    e.sourceID = id
    e.draft = Annotation(tool: .redact, points: [.zero, CGPoint(x: 200, y: 100)])
    e.commit()
    var asked = false
    actionPasteboard.clearContents()
    let before = actionPasteboard.changeCount
    e.finish(.copy) { _, _, _ in
      asked = true
      return false
    }
    XCTAssertTrue(asked)
    XCTAssertEqual(actionPasteboard.changeCount, before)
    XCTAssertFalse(app.busy)
    XCTAssertTrue(e.masked)
    let image = try XCTUnwrap(e.crop())
    let next = try await e.replaceSources(
      with: image, display: NSImage(cgImage: image, size: .zero),
      snapshot: e.session.snapshot(e.full, style: .plain), limit: 2, store: store)
    let revision = try XCTUnwrap(next)
    XCTAssertNotEqual(revision, id)
    e.back(false)
    XCTAssertFalse(e.masked)
    XCTAssertTrue(e.session.undo.isEmpty && e.session.redo.isEmpty)
    XCTAssertEqual(NSBitmapImageRep(cgImage: e.rendered()!).colorAt(x: 23, y: 27)?.redComponent, 0)
    manager.disk.sync {}
    let restored = try archive.load()
    XCTAssertEqual(restored.count, 3)
    for (state, pixels) in restored {
      let affected = state.id != pins[2].id
      XCTAssertEqual(state.sourceID, affected ? revision : nil)
      XCTAssertEqual(state.style.effect, .normal)
      let pixel = NSBitmapImageRep(cgImage: pixels).colorAt(x: 24, y: 43)
      XCTAssertEqual(pixel?.redComponent, affected ? 0 : 1)
    }
    let hits = try await store.search("synthetic")
    XCTAssertTrue(hits.isEmpty)
  }
}

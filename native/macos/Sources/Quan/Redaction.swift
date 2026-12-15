import AppKit
import Darwin

enum SensitiveCategory: String, CaseIterable {
  case phone, email, identity, card, ip, secret, qr, code
  var title: String {
    switch self {
    case .phone: return tr("手机号码", "手機號碼", "Phone numbers")
    case .email: return tr("电子邮箱", "電子郵件地址", "Email addresses")
    case .identity: return tr("中国居民身份证号", "中國居民身分證字號", "Chinese resident ID numbers")
    case .card: return tr("银行卡号", "銀行卡號", "Payment card numbers")
    case .ip: return tr("IP 地址", "IP 位址", "IP addresses")
    case .secret: return tr("常见密钥格式", "常見金鑰格式", "Common secret formats")
    case .qr: return tr("二维码", "行動條碼", "QR codes")
    case .code: return tr("条形码", "條碼", "Barcodes")
    }
  }
  static func enabled(_ prefs: UserDefaults = defaults) -> Set<Self> {
    Set(allCases.filter { !prefs.bool(forKey: "skipMask." + $0.rawValue) })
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
  @MainActor static func settings(_ prefs: UserDefaults = defaults) {
    let alert = NSAlert()
    alert.messageText = tr("一键遮挡", "一鍵遮蔽", "Automatic redaction")
    alert.informativeText = tr(
      "识别完全在本机完成，可能漏报。请检查后再分享。",
      "辨識完全在本機完成，可能會有遺漏。分享前請先檢查。",
      "Detection is local and may miss information. Review before sharing.")
    let boxes = allCases.map { kind in
      let box = NSButton(checkboxWithTitle: kind.title, target: nil, action: nil)
      box.state = enabled(prefs).contains(kind) ? .on : .off
      return box
    }
    let stack = NSStackView(views: boxes)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 7
    stack.setFrameSize(CGSize(width: 320, height: 236))
    alert.accessoryView = stack
    alert.addButton(withTitle: tr("完成", "完成", "Done"))
    alert.addButton(withTitle: tr("取消", "取消", "Cancel"))
    if alert.runModal() == .alertFirstButtonReturn {
      for (kind, box) in zip(allCases, boxes) {
        prefs.set(box.state != .on, forKey: "skipMask." + kind.rawValue)
      }
    }
  }
}

struct SensitiveDetector {
  var enabled = SensitiveCategory.enabled()
  static let patterns: [(SensitiveCategory, NSRegularExpression)] = [
    (SensitiveCategory.email, #"(?i)[\w.%+\-]+@[\w.\-]+\.[a-z]{2,63}"#),
    (
      SensitiveCategory.phone,
      #"(?<!\d)(?:(?:\+?86[ -]?)?1[3-9]\d[ -]?\d{4}[ -]?\d{4}|\+[1-9](?:[\s().-]*\d){7,14}|\(?\d{3}\)?[ -]\d{3}[ -]\d{4})(?!\d)"#
    ),
    (SensitiveCategory.identity, #"(?<!\d)[1-9](?:[ -]?\d){16}[ -]?[0-9Xx](?!\d)"#),
    (SensitiveCategory.card, #"(?<!\d)\d(?:[ -]?\d){12,18}(?!\d)"#),
    (
      SensitiveCategory.ip,
      #"(?i)(?<![a-f\d:])(?:[a-f\d]{0,4}:){2,7}(?:(?:\d{1,3}\.){3}\d{1,3}|[a-f\d]{0,4})(?![a-f\d:]|\.\d)|(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?!\d|\.\d)"#
    ),
    (
      SensitiveCategory.secret,
      #"(?i)\b(?:sk-[a-z0-9_\-]{12,}|gh[pousr]_[a-z0-9_]{16,}|github_pat_[a-z0-9_]{16,}|AKIA[A-Z0-9]{16}|AIza[\w\-]{20,}|xox[baprs]-[\w\-]{10,}|eyJ[\w\-]+\.[\w\-]+\.[\w\-]+)|(?:\b(?:api[ _-]?key|password|secret|token|bearer)|密码|密钥)(?:\s*[:=：]\s*|\s+)["']?[^\s"']{6,}"#
    ),
  ].map { ($0.0, try! NSRegularExpression(pattern: $0.1)) }
  static func validCard(_ s: String) -> Bool {
    let digits = s.compactMap(\.wholeNumberValue)
    guard (13...19).contains(digits.count), Set(digits).count > 1 else { return false }
    var sum = 0
    for (i, d) in digits.reversed().enumerated() {
      let n = i % 2 == 0 ? d : 2 * d
      sum += n > 9 ? n - 9 : n
    }
    return sum % 10 == 0
  }
  static func validID(_ value: String) -> Bool {
    let chars = Array(value.uppercased().filter { $0.isNumber || $0 == "X" })
    guard chars.count == 18 else { return false }
    let numbers = chars.prefix(17).compactMap(\.wholeNumberValue)
    guard numbers.count == 17, let year = Int(String(chars[6..<10])),
      let month = Int(String(chars[10..<12])), let day = Int(String(chars[12..<14])), year >= 1800
    else { return false }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let birthday = DateComponents(calendar: calendar, year: year, month: month, day: day)
    guard birthday.isValidDate, let date = birthday.date, date <= Date() else { return false }
    let weights = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2]
    let checksum = zip(numbers, weights).reduce(0) { $0 + $1.0 * $1.1 }
    return chars[17] == Array("10X98765432")[checksum % 11]
  }
  static func validIP(_ value: String) -> Bool {
    var v4 = in_addr()
    var v6 = in6_addr()
    return inet_pton(AF_INET, value, &v4) == 1 || inet_pton(AF_INET6, value, &v6) == 1
  }
  func matches(_ s: String) -> [(SensitiveCategory, Range<String.Index>)] {
    var result = [(SensitiveCategory, Range<String.Index>)]()
    for (kind, pattern) in Self.patterns where enabled.contains(kind) {
      for match in pattern.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
        guard let range = Range(match.range, in: s) else { continue }
        let value = String(s[range])
        if kind == .card && !Self.validCard(value) { continue }
        if kind == .identity && !Self.validID(value) { continue }
        if kind == .ip && !Self.validIP(value) { continue }
        result.append((kind, range))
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
    for item in result.items {
      if Task.isCancelled { return [] }
      var candidates = [CGRect]()
      if item.kind == .barcode {
        if enabled.contains(item.isQR ? .qr : .code) { candidates.append(item.rect) }
      } else {
        let normalized = item.value.precomposedStringWithCompatibilityMapping
        if !normalized.utf8.elementsEqual(item.value.utf8), !matches(normalized).isEmpty {
          // Unicode compatibility folding may change string indices. Cover
          // the observation instead of using a range from another string.
          candidates.append(item.rect)
        } else {
          for (_, range) in matches(item.value) { candidates.append(item.bounds(of: range)) }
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
      image, codes: !detector.enabled.isDisjoint(with: [.qr, .code]), locations: true)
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

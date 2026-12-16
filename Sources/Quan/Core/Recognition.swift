import AppKit
import CoreML
import OSLog
import Vision

// `VNRecognizedText` is an immutable Vision recognition output.
struct RecognizedItem: @unchecked Sendable {
  enum Kind: Sendable { case text, barcode }
  let kind: Kind
  let value: String
  let rect: CGRect  // image pixels, bottom left origin
  var isQR = false
  var candidate: VNRecognizedText?
  var tile: CGRect = .zero
  func bounds(of range: Range<String.Index>) -> CGRect {
    if let candidate, let box = try? candidate.boundingBox(for: range) {
      let result = RecognitionService.pixels(box.boundingBox, tile: tile)
      if !result.isEmpty { return result }
    }
    guard range != value.startIndex..<value.endIndex, !value.isEmpty, rect.width > 0 else {
      return rect
    }
    let total = value.utf16.count
    guard total > 0 else { return rect }
    let start = value.utf16.distance(from: value.startIndex, to: range.lowerBound)
    let end = value.utf16.distance(from: value.startIndex, to: range.upperBound)
    let x0 = rect.minX + rect.width * CGFloat(start) / CGFloat(total)
    let x1 = rect.minX + rect.width * CGFloat(end) / CGFloat(total)
    let sub = CGRect(x: x0, y: rect.minY, width: max(1, x1 - x0), height: rect.height).integral
    return sub.isEmpty ? rect : sub
  }
}
struct RecognitionResult: Sendable {
  var items = [RecognizedItem]()
  var codes: String {
    items.filter { $0.kind == .barcode }.map(\.value).filter { !$0.isEmpty }.joined(separator: "\n")
  }
  var text: String { items.map(\.value).filter { !$0.isEmpty }.joined(separator: "\n") }
  mutating func merge(_ batch: [RecognizedItem]) {
    for item in batch {
      if let i = items.lastIndex(where: { other in
        guard other.kind == item.kind, other.rect.intersects(item.rect) else { return false }
        let overlap = other.rect.intersection(item.rect)
        return overlap.width * overlap.height > 0.55
          * min(item.rect.width * item.rect.height, other.rect.width * other.rect.height)
      }) {
        if item.value.count > items[i].value.count { items[i] = item }
      } else {
        items.append(item)
      }
    }
  }
  mutating func order() {
    items.sort { $0.rect.maxY > $1.rect.maxY }
    var line = [RecognizedItem]()
    var sorted = [RecognizedItem]()
    for item in items {
      if let first = line.first,
        abs(first.rect.midY - item.rect.midY) > min(first.rect.height, item.rect.height) * 0.55
      {
        sorted += line.sorted { $0.rect.minX < $1.rect.minX }
        line = []
      }
      line.append(item)
    }
    items = sorted + line.sorted { $0.rect.minX < $1.rect.minX }
  }
}

package actor RecognitionService {
  package static let shared = RecognitionService()
  #if DEBUG
    // Hosted macOS runners can expose a virtual GPU that fails Vision requests.
    private static let useCPU = ProcessInfo.processInfo.environment["QUANPASTE_VISION_CPU_ONLY"] == "1"
  #endif
  private var foreground = 0
  package private(set) var requests = 0
  static func pixels(_ normalized: CGRect, tile: CGRect) -> CGRect {
    normalized.applying(CGAffineTransform(scaleX: tile.width, y: tile.height)).offsetBy(
      dx: tile.minX, dy: tile.minY
    ).integral.intersection(tile)
  }
  static func tiles(_ bounds: CGRect) -> [CGRect] {
    var result = [CGRect]()
    let edge: CGFloat = 3072
    let overlap: CGFloat = 320
    var y = bounds.maxY
    while y > 0 {
      let height = min(edge, y)
      var x: CGFloat = 0
      while x < bounds.width {
        let width = min(edge, bounds.width - x)
        result.append(CGRect(x: x, y: y - height, width: width, height: height))
        if x + width >= bounds.width { break }
        x += width - overlap
      }
      if y <= height { break }
      y -= height - overlap
    }
    return result
  }
  func recognize(
    _ image: CGImage, background: Bool = false, codes: Bool = true, locations: Bool = false
  ) async throws -> RecognitionResult {
    requests += 1
    if !background { foreground += 1 }
    defer { if !background { foreground -= 1 } }
    var result = RecognitionResult()
    for rect in Self.tiles(image.pixelBounds) {
      while background && foreground > 0 { try await Task.sleep(for: .milliseconds(20)) }
      try Task.checkCancellation()
      let batch = try autoreleasepool { () throws -> [RecognizedItem] in
        let top = CGRect(
          x: rect.minX, y: CGFloat(image.height) - rect.maxY, width: rect.width, height: rect.height
        )
        guard let cut = image.cropping(to: top) else {
          Log.ocr.error(
            "Failed to crop OCR tile \(Int(rect.width), privacy: .public)x\(Int(rect.height), privacy: .public)")
          throw CocoaError(.fileReadCorruptFile)
        }
        // Small strips of mixed Chinese and Latin text benefit from a larger
        // raster. The aspect ratio stays fixed, so Vision's normalized boxes
        // still map directly to the original tile. Keep the longest edge <= 3072.
        let tile: CGImage
        if min(cut.width, cut.height) < 360, max(cut.width, cut.height) <= 1536,
          let ctx = RenderPipeline.bitmap(2 * cut.width, 2 * cut.height)
        {
          ctx.interpolationQuality = .high
          ctx.draw(cut, in: CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
          tile = ctx.makeImage() ?? cut
        } else {
          tile = cut
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        let supported = try request.supportedRecognitionLanguages()
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"].filter {
          supported.contains($0)
        }
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.003
        let barcodes = VNDetectBarcodesRequest()
        let requests: [VNRequest] = codes ? [request, barcodes] : [request]
        #if DEBUG
          if Self.useCPU {
            for visionRequest in requests {
              for (stage, devices) in try visionRequest.supportedComputeStageDevices {
                for case .cpu(let cpu) in devices {
                  visionRequest.setComputeDevice(.cpu(cpu), for: stage)
                }
              }
            }
          }
        #endif
        try VNImageRequestHandler(cgImage: tile, orientation: .up, options: [:]).perform(requests)
        var batch = [RecognizedItem]()
        for observation in request.results ?? [] {
          guard let candidate = observation.topCandidates(1).first, !candidate.string.isEmpty else {
            continue
          }
          batch.append(
            RecognizedItem(
              kind: .text, value: candidate.string,
              rect: Self.pixels(observation.boundingBox, tile: rect),
              candidate: locations ? candidate : nil, tile: rect))
        }
        if codes {
          for code in barcodes.results ?? [] {
            batch.append(
              RecognizedItem(
                kind: .barcode, value: code.payloadStringValue ?? "",
                rect: Self.pixels(code.boundingBox, tile: rect),
                isQR: code.symbology == .qr || code.symbology == .microQR))
          }
        }
        return batch
      }
      try Task.checkCancellation()
      result.merge(batch)
      await Task.yield()
    }
    result.order()
    return result
  }
}

@MainActor final class RecognitionPanel: NSObject, NSWindowDelegate {
  static let shared = RecognitionPanel()
  private var window: NSPanel?
  private var task: Task<Void, Never>?
  private var output: NSTextView?
  private var result: RecognitionResult?
  private var pasteboard: NSPasteboard?
  func show(_ image: CGImage, pasteboard: NSPasteboard = AppEnvironment.current.pasteboard) {
    close()
    self.pasteboard = pasteboard
    let panel = NSPanel(
      contentRect: CGRect(x: 0, y: 0, width: 500, height: 350),
      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.title = tr("ocr.local_text_and_barcode")
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
    panel.delegate = self
    panel.hidesOnDeactivate = false
    let scroll = NSTextView.scrollableTextView()
    let text = scroll.documentView as! NSTextView
    text.isEditable = false
    text.isSelectable = true
    text.textContainerInset = NSSize(width: 12, height: 12)
    text.font = .systemFont(ofSize: 15)
    text.string = tr("ocr.recognizing_on_this_mac")
    let copy = NSButton(
      title: tr("ocr.copy_all"), target: self, action: #selector(copyAll))
    copy.isEnabled = false
    let selected = NSButton(
      title: tr("ocr.copy_selection"), target: self, action: #selector(copySelected))
    let codes = NSButton(
      title: tr("ocr.copy_codes"), target: self, action: #selector(copyCodes))
    selected.isEnabled = false
    codes.isEnabled = false
    let buttons = NSStackView(views: [selected, codes, copy])
    buttons.spacing = 8
    let stack = NSStackView(views: [scroll, buttons])
    stack.orientation = .vertical
    stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
    scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
    panel.contentView = stack
    panel.minSize = CGSize(width: 410, height: 200)
    panel.center()
    panel.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    window = panel
    output = text
    task = Task {
      do {
        let recognized = try await RecognitionService.shared.recognize(image)
        try Task.checkCancellation()
        result = recognized
        let value = recognized.text
        codes.isEnabled = !recognized.codes.isEmpty
        selected.isEnabled = !value.isEmpty
        text.string = value.isEmpty ? tr("ocr.no_text_or_codes") : value
        copy.isEnabled = !value.isEmpty
      } catch {
        if !Task.isCancelled {
          Log.ocr.error("Recognition panel failed: \(error.localizedDescription, privacy: .public)")
          text.string = error.localizedDescription
        }
      }
    }
  }
  private func copy(_ value: String?) {
    guard let value, !value.isEmpty else {
      NSSound.beep()
      return
    }
    let pb = pasteboard ?? AppEnvironment.current.pasteboard
    pb.clearContents()
    pb.setString(value, forType: .string)
  }
  @objc func copySelected() {
    guard let output else { return }
    copy((output.string as NSString).substring(with: output.selectedRange()))
  }
  @objc func copyCodes() { copy(result?.codes) }
  @objc func copyAll() { copy(result?.text) }
  func close() { window?.close() }
  func windowWillClose(_ notification: Notification) {
    task?.cancel()
    task = nil
    output?.string = ""
    output = nil
    result = nil
    pasteboard = nil
    window = nil
  }
}

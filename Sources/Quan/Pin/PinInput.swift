import AppKit

final class PinDrop: NSView {
  static let types: [NSPasteboard.PasteboardType] = [
    .fileURL, .png, .tiff, .init("public.jpeg"), .init("org.webmproject.webp"),
    .init("public.heic"), .init("com.compuserve.gif"),
  ]
  let environment: AppEnvironment
  var alternateClick: ((NSEvent) -> Void)?
  private var trackingButton: Int?
  init(frame: NSRect, environment: AppEnvironment = .current) {
    self.environment = environment
    super.init(frame: frame)
    registerForDraggedTypes(Self.types)
    autoresizingMask = [.width, .height]
  }
  required init?(coder: NSCoder) { fatalError() }
  // Remain hit-testable for dragging. Let the status button track ordinary clicks.
  override func mouseDown(with event: NSEvent) { superview?.mouseDown(with: event) }
  override func mouseUp(with event: NSEvent) { superview?.mouseUp(with: event) }
  // NSButton does not reliably track secondary clicks if it has no context menu.
  override func rightMouseDown(with event: NSEvent) { trackingButton = event.buttonNumber }
  override func otherMouseDown(with event: NSEvent) { trackingButton = event.buttonNumber }
  override func rightMouseUp(with event: NSEvent) { release(event) }
  override func otherMouseUp(with event: NSEvent) { release(event) }
  private func release(_ event: NSEvent) {
    defer { trackingButton = nil }
    guard trackingButton == event.buttonNumber,
      bounds.contains(convert(event.locationInWindow, from: nil))
    else { return }
    alternateClick?(event)
  }
  override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { .copy }
  override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
    environment.agent.pinInput(sender.draggingPasteboard, allowText: false) != nil
  }
}

extension Agent {
  @discardableResult func pinInput(_ pb: NSPasteboard, allowText: Bool = true) -> Pin? {
    if let link = pb.string(forType: .fileURL), let file = URL(string: link),
      file.isFileURL, let img = try? Codec.read(file)
    {
      return pin(NSImage(cgImage: img, size: .zero))
    }
    // A browser may advertise a remote URL and also provide raw image bytes.
    // Use the local representation, never resolve a URL to download the image.
    for type in PinDrop.types.dropFirst() where pb.types?.contains(type) == true {
      if let data = pb.data(forType: type), let image = NSImage(data: data), image.isValid {
        return pin(image)
      }
    }
    if allowText, let image = NSImage(pasteboard: pb) { return pin(image) }
    guard allowText, let s = pb.string(forType: .string), !s.isEmpty else { return nil }
    if s.count == 7, s.first == "#", s.dropFirst().allSatisfy(\.isHexDigit),
      let rgb = Int(s.dropFirst(), radix: 16)
    {
      let p = pin(Pin.swatch(rgb))
      p.card = rgb
      return p
    }
    let label = NSTextField(wrappingLabelWithString: s)
    label.font = .systemFont(ofSize: 18)
    label.frame.size.width = 360
    let height = label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: 360, height: 10000))
      .height
    let size = CGSize(width: 400, height: min(1200, height + 40))
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor.textBackgroundColor.setFill()
    NSRect(origin: .zero, size: size).fill()
    label.frame = NSRect(origin: .zero, size: size).insetBy(dx: 20, dy: 20)
    label.draw(label.bounds)
    image.unlockFocus()
    return pin(image)
  }
}

extension Pin {
  static func swatch(_ rgb: Int, format: Int32 = 0) -> NSImage {
    let color = NSColor(rgb: rgb)
    let title = Rules.color(rgb: rgb, mode: Int(format))
    let luminance =
      color.redComponent * 0.299 + color.greenComponent * 0.587 + color.blueComponent * 0.114
    return NSImage(size: CGSize(width: 264, height: 92), flipped: false) { r in
      color.setFill()
      r.fill()
      let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 16, weight: .medium),
        .foregroundColor: luminance > 0.6 ? NSColor.black : NSColor.white,
      ]
      let size = title.size(withAttributes: attrs)
      title.draw(
        at: CGPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2), withAttributes: attrs)
      return true
    }
  }
  func cardMenu(_ parent: NSMenu) {
    guard let card else { return }
    let menu = parent.group(tr("pin.color_card"))
    menu.command(tr("pin.edit_color")) { [weak self] in
      guard let self, let value = askText(tr("pin.color"), String(format: "#%06X", card))
      else {
        return
      }
      let hex = value.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
      guard hex.count == 6, hex.allSatisfy(\.isHexDigit), let rgb = Int(hex, radix: 16) else {
        NSSound.beep()
        return
      }
      self.card = rgb
      image = Pin.swatch(rgb)
    }
    for mode: Int32 in [0, 1, 2] {
      let text = Rules.color(rgb: card, mode: Int(mode))
      menu.command(tr("pin.show_and_copy") + text) { [weak self] in
        guard let self else { return }
        image = Pin.swatch(card, format: mode)
        environment.pasteboard.clearContents()
        environment.pasteboard.setString(text, forType: .string)
      }
    }
  }
}

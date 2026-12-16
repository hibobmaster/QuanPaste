import AppKit
import CoreImage

struct PinTransform: Codable, Equatable, Sendable {
  enum Effect: String, Codable, CaseIterable, Sendable {
    case normal, gray, invert
    var label: String {
      switch self {
      case .normal: return tr("pin.original")
      case .gray: return tr("pin.grayscale")
      case .invert: return tr("pin.invert")
      }
    }
  }
  enum Backdrop: String, Codable, CaseIterable, Sendable {
    case transparent, checker, dark, light
    var label: String {
      switch self {
      case .transparent: return tr("pin.transparent")
      case .checker: return tr("pin.checkerboard")
      case .dark: return tr("pin.dark")
      case .light: return tr("pin.light")
      }
    }
    func fill(_ rect: CGRect) {
      switch self {
      case .transparent: return
      case .dark:
        NSColor(white: 0.1, alpha: 1).setFill()
        rect.fill()
      case .light:
        NSColor.white.setFill()
        rect.fill()
      case .checker:
        NSColor(white: 0.7, alpha: 1).setFill()
        rect.fill()
        NSColor(white: 0.88, alpha: 1).setFill()
        for i in 0..<Int(ceil(rect.width / 10)) {
          for j in 0..<Int(ceil(rect.height / 10)) where (i + j) % 2 == 0 {
            CGRect(x: i * 10, y: j * 10, width: 10, height: 10).fill()
          }
        }
      }
    }
  }
  var turn = 0
  var flip = false
  var effect = Effect.normal
  var background = Backdrop.transparent
  var region: CGRect?
  func render(_ source: CGImage) -> CGImage? {
    let swap = turn % 2 != 0
    let w = swap ? source.height : source.width
    let h = swap ? source.width : source.height
    var picture = source
    if effect != .normal {
      let input = CIImage(cgImage: source)
      let output =
        effect == .invert
        ? input.applyingFilter("CIColorInvert")
        : input.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
      guard let result = CIContext().createCGImage(output, from: input.extent) else { return nil }
      picture = result
    }
    if turn == 0 && !flip && region == nil { return picture }
    let full = CGRect(x: 0, y: 0, width: w, height: h)
    let target = (region ?? full).integral.intersection(full)
    guard !target.isEmpty, let ctx = RenderPipeline.bitmap(Int(target.width), Int(target.height))
    else { return nil }
    ctx.translateBy(x: full.midX - target.minX, y: full.midY - target.minY)
    ctx.rotate(by: CGFloat(turn) * .pi / 2)
    ctx.scaleBy(x: flip ? -1 : 1, y: 1)
    ctx.draw(
      picture,
      in: source.pixelBounds.offsetBy(
        dx: -CGFloat(source.width) / 2, dy: -CGFloat(source.height) / 2))
    return ctx.makeImage()
  }
  static func size(_ input: String, relativeTo base: CGSize) -> CGSize? {
    let result: CGSize
    if input.hasSuffix("%"), let percent = Double(input.dropLast()), percent.isFinite, percent > 0 {
      result = CGSize(width: base.width * percent / 100, height: base.height * percent / 100)
    } else if let size = CaptureRegion.size(input) {
      result = size
    } else {
      return nil
    }
    guard max(result.width, result.height) <= 16000, min(result.width, result.height) >= 1 else {
      return nil
    }
    return result
  }
}

extension NSMenu {
  @discardableResult func command(
    _ title: String, checked: Bool = false, _ body: @escaping () -> Void
  ) -> NSMenuItem {
    let entry = MenuCommand(title, checked: checked, body)
    addItem(entry)
    return entry
  }
  func group(_ title: String) -> NSMenu {
    let root = NSMenuItem()
    root.title = title
    let sub = NSMenu()
    root.submenu = sub
    addItem(root)
    return sub
  }
}

extension Pin {
  var base: CGImage? { image.cgImage(forProposedRect: nil, context: nil, hints: nil) }
  var pixels: CGImage? {
    if let current { return current }
    guard let src = base else { return nil }
    current = transform.render(src)
    return current
  }
  var originalSize: CGSize {
    guard let base else { return image.size }
    let ratio = CGFloat(base.width) / max(1, image.size.width)
    let size = pixels?.pixelBounds.size ?? base.pixelBounds.size
    return CGSize(width: size.width / ratio, height: size.height / ratio)
  }
  func editPin() {
    guard !environment.agent.busy, let img = pixels else { return }
    let doc = ImageDocument(source: img, scale: CGFloat(img.width) / max(1, originalSize.width))
    let editor = environment.agent.edit(doc, on: window?.screen)
    editor?.frameStyle = .plain
    editor?.sourcePin = self
    editor?.sourceID = sourceID
    editor?.tool = .rectangle
  }
  func savePin() {
    guard let image = pixels else { return }
    let env = environment
    Task { @MainActor in
      do { _ = try await Export(environment: env).saveAs(image, environment: env) } catch {
        alert(error.localizedDescription)
      }
    }
  }
  func restoreSize() {
    if let frame = thumbnailFrame {
      window?.setFrame(frame, display: true)
      thumbnailFrame = nil
      transform.region = nil
    } else {
      transform.turn = 0
      transform.flip = false
      resize(image.size)
    }
  }
  func resize(_ newSize: CGSize) {
    environment.agent.pinManager.changed()
    guard let window else { return }
    let r = window.frame
    let size = CGSize(width: max(1, newSize.width), height: max(1, newSize.height))
    window.setFrame(
      CGRect(
        x: r.midX - size.width / 2, y: r.midY - size.height / 2, width: size.width,
        height: size.height), display: true)
  }
  func thumbnail() {
    if thumbnailFrame == nil { thumbnailFrame = window?.frame }
    let ratio = 160 / max(1, max(bounds.width, bounds.height))
    resize(CGSize(width: bounds.width * ratio, height: bounds.height * ratio))
  }
  func cropRegion(_ rect: CGRect, temporary: Bool) {
    guard let img = pixels, rect.width >= 2, rect.height >= 2 else { return }
    let pixelsPerX = CGFloat(img.width) / bounds.width
    let pixelsPerY = CGFloat(img.height) / bounds.height
    let crop = rect.applying(CGAffineTransform(scaleX: pixelsPerX, y: pixelsPerY)).integral
      .intersection(img.pixelBounds)
    guard !crop.isEmpty else { return }
    if temporary {
      if thumbnailFrame == nil { thumbnailFrame = window?.frame }
      let offset = transform.region?.origin ?? .zero
      transform.region = crop.offsetBy(dx: offset.x, dy: offset.y)
    } else {
      guard let cut = RenderPipeline().render(ImageDocument(source: img), region: crop) else {
        return
      }
      let scale = CGFloat(img.width) / max(1, originalSize.width)
      image = NSImage(
        cgImage: cut, size: CGSize(width: crop.width / scale, height: crop.height / scale))
      thumbnailFrame = nil
      card = nil
      let bg = transform.background
      transform = PinTransform(background: bg)
    }
    if let w = window {
      w.setFrame(rect.offsetBy(dx: w.frame.minX, dy: w.frame.minY), display: true)
    }
  }
  func appearanceMenu(_ m: NSMenu) {
    let size = m.group(tr("pin.size_and_thumbnail"))
    size.command(tr("pin.restore_size")) { [weak self] in self?.restoreSize() }
    size.command(tr("pin.set_size_or_scale")) { [weak self] in
      guard let self,
        let input = askText(
          tr("pin.size_or_percentage"), "100%", hint: "800 × 600  /  50%")
      else { return }
      guard let result = PinTransform.size(input, relativeTo: originalSize) else {
        NSSound.beep()
        return
      }
      resize(result)
    }
    size.command(tr("pin.thumbnail_160_pt")) { [weak self] in
      self?.thumbnail()
    }
    size.command(tr("pin.select_thumbnail_region")) { [weak self] in
      self?.cropMode = .thumbnail
    }
    m.command(tr("pin.rotate")) { [weak self] in
      guard let self else { return }
      if thumbnailFrame != nil { restoreSize() }
      transform.turn = (transform.turn + 1) % 4
      resize(CGSize(width: bounds.height, height: bounds.width))
    }
    m.command(tr("pin.flip"), checked: transform.flip) { [weak self] in
      if self?.thumbnailFrame != nil { self?.restoreSize() }
      self?.transform.flip.toggle()
    }
    let effects = m.group(tr("pin.image_effects"))
    for effect in PinTransform.Effect.allCases {
      effects.command(effect.label, checked: transform.effect == effect) { [weak self] in
        self?.transform.effect = effect
      }
    }
    let backdrop = m.group(tr("pin.background"))
    for bg in PinTransform.Backdrop.allCases {
      backdrop.command(bg.label, checked: transform.background == bg) { [weak self] in
        self?.transform.background = bg
      }
    }
  }
}

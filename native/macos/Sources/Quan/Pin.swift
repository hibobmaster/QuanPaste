import AppKit

class Pin: NSView {
  let id: UUID
  var needsArchiveImage = true
  var card: Int?
  var sourceID: String? { didSet { app.pinManager.changed() } }
  var groupName = "" { didSet { app.pinManager.changed() } }
  var image: NSImage {
    didSet {
      needsArchiveImage = true
      app.pinManager.changed()
      current = nil
      needsDisplay = true
    }
  }
  var current: CGImage?
  var transform = PinTransform() {
    didSet {
      app.pinManager.changed()
      current = nil
      needsDisplay = true
    }
  }
  var thumbnailFrame: CGRect?
  enum Crop { case thumbnail, permanent }
  var cropMode: Crop? {
    didSet {
      cropStart = nil
      cropBox = nil
      needsDisplay = true
    }
  }
  var cropStart: CGPoint?
  var cropBox: CGRect?
  private let controls = NSStackView()
  override var acceptsFirstResponder: Bool { true }
  override func viewDidMoveToWindow() { window?.makeFirstResponder(self) }
  override func mouseEntered(with event: NSEvent) {
    // Keep very small pins draggable. The context menu remains available at every size.
    controls.isHidden = bounds.width < 64 || bounds.height < 36
  }
  override func mouseExited(with event: NSEvent) { controls.isHidden = true }
  override func keyDown(with e: NSEvent) {
    let mods = e.modifierFlags.intersection([.command, .shift, .option, .control])
    if e.keyCode == 53, cropMode != nil {
      cropMode = nil
      return
    }
    if mods == .command && e.keyCode == 1 {
      savePin()
      return
    }
    if mods.isEmpty && e.keyCode == 49 {
      editPin()
      return
    }
    if mods == .command && e.keyCode == 8 {
      copyImage()
    } else if (mods == .command && e.keyCode == 13) || (mods.isEmpty && e.keyCode == 53) {
      if !e.isARepeat { closePin() }
    } else {
      super.keyDown(with: e)
    }
  }
  @objc private func copyImage() {
    copy(to: .general)
  }
  func copy(to pb: NSPasteboard) {
    guard let transformed = pixels else { return }
    pb.clearContents()
    pb.writeObjects([NSImage(cgImage: transformed, size: originalSize)])
  }
  @objc func closePin() {
    guard let panel = window else { return }
    app.pinManager.remove(self)
    panel.close()
    panel.contentView = nil
  }
  var locked = false { didSet { app.pinManager.changed() } }
  init(_ img: NSImage, id: UUID = UUID()) {
    self.id = id
    image = img
    super.init(frame: .zero)
    registerForDraggedTypes(PinDrop.types)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self,
        userInfo: nil))
    controls.isHidden = true
    controls.spacing = 2
    controls.wantsLayer = true
    controls.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor
    controls.layer?.cornerRadius = 6
    for (name, title, action) in [
      ("doc.on.doc", tr("复制", "Copy") + "  ⌘C", #selector(copyImage)),
      ("xmark", tr("关闭", "Close") + "  Esc", #selector(closePin)),
    ] {
      let button = NSButton(
        image: NSImage(systemSymbolName: name, accessibilityDescription: title)!, target: self,
        action: action)
      button.isBordered = false
      button.contentTintColor = .white
      button.toolTip = title
      button.widthAnchor.constraint(equalToConstant: 26).isActive = true
      button.heightAnchor.constraint(equalToConstant: 26).isActive = true
      controls.addArrangedSubview(button)
    }
    addSubview(controls)
    controls.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      controls.topAnchor.constraint(equalTo: topAnchor, constant: 5),
      controls.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
    ])
  }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(_ dirty: NSRect) {
    let c = NSGraphicsContext.current!.cgContext
    c.clear(bounds)
    transform.background.fill(bounds)
    if let pixels { c.draw(pixels, in: bounds) }
    if app.pinManager.selected.contains(id) {
      c.setStrokeColor(NSColor.systemBlue.cgColor)
      c.stroke(bounds.insetBy(dx: 1, dy: 1), width: 2)
    }
    if cropMode != nil {
      if let cropBox {
        c.addRect(bounds)
        c.addRect(cropBox)
        c.setFillColor(NSColor.black.withAlphaComponent(0.45).cgColor)
        c.fillPath(using: .evenOdd)
        c.setStrokeColor(NSColor.white.cgColor)
        c.stroke(cropBox, width: 1)
      } else {
        (tr("拖动框选 · Esc 取消", "Drag to crop · Esc to cancel") as NSString).draw(
          at: CGPoint(x: 4, y: 4),
          withAttributes: [.backgroundColor: NSColor.black, .foregroundColor: NSColor.white])
      }
    }
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) {
    window?.makeKey()
    window?.makeFirstResponder(self)
    if e.modifierFlags.contains(.command) {
      app.pinManager.toggle(self)
      return
    }
    if cropMode != nil {
      cropStart = e.locationInWindow
      return
    }
    guard !locked else { return }
    if e.clickCount == 2 {
      restoreSize()
    } else {
      app.pinManager.startDragging(self, at: NSEvent.mouseLocation)
    }
  }
  override func mouseDragged(with e: NSEvent) {
    guard let p = cropStart else {
      app.pinManager.drag(to: NSEvent.mouseLocation)
      return
    }
    cropBox = Annotation(tool: .move, points: [p, e.locationInWindow]).box.intersection(bounds)
    needsDisplay = true
  }
  override func mouseUp(with e: NSEvent) {
    app.pinManager.endDragging()
    if let mode = cropMode, let rect = cropBox {
      cropRegion(rect, temporary: mode == .thumbnail)
      cropMode = nil
    }
  }
  override func scrollWheel(with e: NSEvent) {
    guard !locked, let w = window else { return }
    if e.modifierFlags.contains(.option) {
      app.pinManager.alpha(app.pinManager.targets(self), delta: e.scrollingDeltaY / 100)
      return
    }
    app.pinManager.changed()
    let f = exp(max(-0.2, min(0.2, e.scrollingDeltaY / 100)))
    if max(bounds.width, bounds.height) * f < 16000 && max(bounds.width, bounds.height) * f > 20 {
      w.setFrame(
        w.frame.insetBy(dx: bounds.width * (1 - f) / 2, dy: bounds.height * (1 - f) / 2),
        display: true)
    }
  }
  override func menu(for event: NSEvent) -> NSMenu? {
    let m = NSMenu()
    m.command(tr("复制", "Copy") + "   ⌘C") { [weak self] in self?.copyImage() }
    m.command(tr("另存为…", "Save As…") + "   ⌘S") { [weak self] in self?.savePin() }
    m.command(tr("编辑标注", "Edit") + "   Space") { [weak self] in self?.editPin() }
    m.command(tr("裁剪", "Crop")) { [weak self] in self?.cropMode = .permanent }
    m.addItem(.separator())
    m.command(tr("识别文字与条码", "Recognize text and codes")) { [weak self] in
      if let img = self?.pixels { RecognitionPanel.shared.show(img) }
    }
    cardMenu(m)
    appearanceMenu(m)
    app.pinManager.addCommands(to: m, for: self)
    m.addItem(.separator())
    m.command(tr("置顶", "Always on top"), checked: window?.level == .floating) { [weak self] in
      guard let w = self?.window else { return }
      app.pinManager.changed()
      w.level = w.level == .floating ? .normal : .floating
    }
    m.command(
      tr("所有桌面", "All Spaces"),
      checked: window?.collectionBehavior.contains(.canJoinAllSpaces) == true
    ) { [weak self] in
      app.pinManager.changed()
      self?.window?.collectionBehavior.formSymmetricDifference(.canJoinAllSpaces)
    }
    m.command(tr("锁定", "Lock"), checked: locked) { [weak self] in self?.locked.toggle() }
    m.command(tr("鼠标穿透", "Click through")) { [weak self] in self?.window?.ignoresMouseEvents = true
    }
    m.addItem(.separator())
    m.command(tr("关闭", "Close") + "   Esc") { [weak self] in self?.closePin() }
    return m
  }
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    app.pinInput(sender.draggingPasteboard, allowText: false) != nil
  }
}

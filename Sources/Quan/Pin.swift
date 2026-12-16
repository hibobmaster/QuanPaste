import AppKit

class Pin: NSView {
  let id: UUID
  var needsArchiveImage = true
  var card: Int?
  var sourceID: String? { didSet { app.pinManager.changed() } }
  var groupName = "" {
    didSet {
      app.pinManager.pruneOrder()
      app.pinManager.changed()
    }
  }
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
  static func shortcut(_ id: String) -> String {
    guard let action = LocalBinding.all.first(where: { $0.id == "pin." + id }) else { return "" }
    return "   " + action.value().label
  }
  override func mouseEntered(with event: NSEvent) {
    controls.arrangedSubviews.first?.toolTip = tr("复制", "複製", "Copy") + Self.shortcut("copy")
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
    let command = LocalBinding.match("pin", e)
    if command == "pin.save" {
      savePin()
      return
    }
    if command == "pin.edit" {
      editPin()
      return
    }
    if command == "pin.copy" {
      copyImage()
    } else if command == "pin.close" || (mods.isEmpty && e.keyCode == 53) {
      if !e.isARepeat { closePin() }
    } else {
      super.keyDown(with: e)
    }
  }
  @objc private func copyImage() {
    Task { await copy(to: actionPasteboard) }
  }
  func copy(to pb: NSPasteboard, withFile: Bool = false) async {
    guard let transformed = pixels else { return }
    do {
      try await ImageTransfer.copy(transformed, size: originalSize, withFile: withFile, to: pb)
    } catch { alert(error.localizedDescription) }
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
      ("doc.on.doc", tr("复制", "複製", "Copy") + Self.shortcut("copy"), #selector(copyImage)),
      ("xmark", tr("关闭", "關閉", "Close") + "  Esc", #selector(closePin)),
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
        (tr("拖动框选 · Esc 取消", "拖曳框選 · Esc 取消", "Drag to crop · Esc to cancel") as NSString).draw(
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
    m.command(tr("复制", "複製", "Copy") + Self.shortcut("copy")) { [weak self] in self?.copyImage() }
    m.command(tr("复制图片和文件", "複製圖片與檔案", "Copy image and file")) { [weak self] in
      Task { await self?.copy(to: actionPasteboard, withFile: true) }
    }
    m.command(tr("用外部应用打开", "以外部 App 開啟", "Open in external app")) { [weak self] in
      guard let img = self?.pixels, let target = ImageTransfer.target() else { return }
      Task {
        do { try await ImageTransfer.open(img, with: target) } catch {
          alert(error.localizedDescription)
        }
      }
    }
    m.command(tr("另存为…", "另存新檔…", "Save As…") + Self.shortcut("save")) { [weak self] in self?.savePin() }
    m.command(tr("编辑标注", "編輯標註", "Edit") + Self.shortcut("edit")) { [weak self] in self?.editPin() }
    m.command(tr("裁剪", "裁切", "Crop")) { [weak self] in self?.cropMode = .permanent }
    m.addItem(.separator())
    m.command(tr("识别文字与条码", "辨識文字與條碼", "Recognize text and codes")) { [weak self] in
      if let img = self?.pixels { RecognitionPanel.shared.show(img) }
    }
    cardMenu(m)
    appearanceMenu(m)
    app.pinManager.addCommands(to: m, for: self)
    m.addItem(.separator())
    m.command(tr("置顶", "置頂", "Always on top"), checked: window?.level == .floating) { [weak self] in
      guard let w = self?.window else { return }
      app.pinManager.changed()
      w.level = w.level == .floating ? .normal : .floating
    }
    m.command(
      tr("所有桌面", "所有桌面", "All Spaces"),
      checked: window?.collectionBehavior.contains(.canJoinAllSpaces) == true
    ) { [weak self] in
      app.pinManager.changed()
      self?.window?.collectionBehavior.formSymmetricDifference(.canJoinAllSpaces)
    }
    m.command(tr("锁定", "鎖定", "Lock"), checked: locked) { [weak self] in self?.locked.toggle() }
    m.command(tr("鼠标穿透", "滑鼠穿透", "Click through")) { [weak self] in
      self?.window?.ignoresMouseEvents = true
      app.pinManager.changed()
    }
    m.addItem(.separator())
    m.command(tr("关闭", "關閉", "Close") + Self.shortcut("close") + " / Esc") { [weak self] in
      self?.closePin()
    }
    return m
  }
  override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { .copy }
  override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
    app.pinInput(sender.draggingPasteboard, allowText: false) != nil
  }
}

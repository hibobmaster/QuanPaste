import AppKit

class Pin: NSView {
  let image: NSImage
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
    if mods == .command && e.keyCode == 8 {
      copyImage()
    } else if (mods == .command && e.keyCode == 13) || (mods.isEmpty && e.keyCode == 53) {
      if !e.isARepeat { closePin() }
    } else {
      super.keyDown(with: e)
    }
  }
  @objc private func copyImage() {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.writeObjects([image])
  }
  @objc func closePin() {
    guard let panel = window else { return }
    app.pins.removeAll { $0 === panel }
    panel.close()
    panel.contentView = nil
  }
  var locked = false, flip = false, turn = 0
  init(_ img: NSImage) {
    image = img
    super.init(frame: .zero)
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
    let s = turn % 2 == 0 ? bounds.size : NSSize(width: bounds.height, height: bounds.width)
    c.translateBy(x: bounds.midX, y: bounds.midY)
    c.rotate(by: CGFloat(turn) * CGFloat.pi / 2)
    c.scaleBy(x: flip ? -1 : 1, y: 1)
    image.draw(in: NSRect(x: -s.width / 2, y: -s.height / 2, width: s.width, height: s.height))
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) {
    window?.makeKey()
    window?.makeFirstResponder(self)
    guard !locked else { return }
    if e.clickCount == 2 {
      turn = 0
      window?.setContentSize(image.size)
      needsDisplay = true
    } else {
      window?.performDrag(with: e)
    }
  }
  override func scrollWheel(with e: NSEvent) {
    guard !locked, let w = window else { return }
    if e.modifierFlags.contains(.option) {
      w.alphaValue = max(0.1, min(1, w.alphaValue + e.scrollingDeltaY / 100))
      return
    }
    let f = exp(max(-0.2, min(0.2, e.scrollingDeltaY / 100)))
    if max(bounds.width, bounds.height) * f < 16000 && max(bounds.width, bounds.height) * f > 20 {
      w.setFrame(
        w.frame.insetBy(dx: bounds.width * (1 - f) / 2, dy: bounds.height * (1 - f) / 2),
        display: true)
    }
  }
  override func menu(for event: NSEvent) -> NSMenu? {
    let m = NSMenu()
    for (i, n)
      in (zh
      ? ["旋转", "翻转", "锁定", "鼠标穿透", "复制", "关闭"]
      : ["Rotate", "Flip", "Lock", "Click through", "Copy", "Close"]).enumerated()
    {
      let a = item(n, self, #selector(handle(_:)), i)
      if i == 2 && locked { a.state = .on }
      m.addItem(a)
    }
    return m
  }
  @objc func handle(_ s: NSMenuItem) {
    switch s.tag {
    case 0:
      turn = (turn + 1) % 4
      window?.setContentSize(NSSize(width: bounds.height, height: bounds.width))
    case 1: flip.toggle()
    case 2: locked.toggle()
    case 3: window?.ignoresMouseEvents = true
    case 4: copyImage()
    default: closePin()
    }
    needsDisplay = true
  }
}

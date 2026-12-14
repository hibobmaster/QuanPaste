import AppKit

class Pin: NSView {
  let image: NSImage
  var locked = false, flip = false, turn = 0
  init(_ img: NSImage) {
    image = img
    super.init(frame: .zero)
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
    case 4:
      NSPasteboard.general.clearContents()
      NSPasteboard.general.writeObjects([image])
    default:
      guard let panel = window else { return }
      app.pins.removeAll { $0 === panel }
      panel.close()
      panel.contentView = nil
      return
    }
    needsDisplay = true
  }
}

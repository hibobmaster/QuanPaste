package import AppKit

package class Pin: NSView {
  let environment: AppEnvironment
  package let id: UUID
  var needsArchiveImage = true
  var card: Int?
  package var sourceID: String? { didSet { environment.agent.pinManager.changed() } }
  var groupName = "" {
    didSet {
      environment.agent.pinManager.pruneOrder()
      environment.agent.pinManager.changed()
    }
  }
  var image: NSImage {
    didSet {
      needsArchiveImage = true
      environment.agent.pinManager.changed()
      current = nil
      needsDisplay = true
    }
  }
  var current: CGImage?
  var transform = PinTransform() {
    didSet {
      environment.agent.pinManager.changed()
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
  override package var acceptsFirstResponder: Bool { true }
  override package func viewDidMoveToWindow() { window?.makeFirstResponder(self) }
  static func shortcut(_ id: String, prefs: UserDefaults = AppEnvironment.current.preferences)
    -> String
  {
    guard let action = LocalBinding.all.first(where: { $0.id == "pin." + id }) else { return "" }
    return "   " + action.value(prefs).label
  }
  override package func mouseEntered(with event: NSEvent) {
    controls.arrangedSubviews.first?.toolTip =
      tr("advanced.copy") + Self.shortcut("copy", prefs: environment.preferences)
    // Keep very small pins draggable. The context menu remains available at every size.
    controls.isHidden = bounds.width < 64 || bounds.height < 36
  }
  override package func mouseExited(with event: NSEvent) { controls.isHidden = true }
  override package func keyDown(with e: NSEvent) {
    let mods = e.modifierFlags.intersection([.command, .shift, .option, .control])
    if e.keyCode == 53, cropMode != nil {
      cropMode = nil
      return
    }
    let command = LocalBinding.match("pin", e, prefs: environment.preferences)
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
    Task { await copy(to: environment.pasteboard) }
  }
  func copy(to pb: NSPasteboard, withFile: Bool = false) async {
    guard let transformed = pixels else { return }
    do {
      try await ImageTransfer.copy(
        transformed, size: originalSize, withFile: withFile,
        preferences: environment.preferences, directory: environment.transfersDirectory, to: pb)
    } catch { alert(error.localizedDescription) }
  }
  @objc package func closePin() {
    guard let panel = window else { return }
    environment.agent.pinManager.remove(self)
    panel.close()
    panel.contentView = nil
  }
  var locked = false { didSet { environment.agent.pinManager.changed() } }
  init(_ img: NSImage, id: UUID = UUID(), environment: AppEnvironment = .current) {
    self.environment = environment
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
    let copyTip = tr("advanced.copy") + Self.shortcut("copy", prefs: environment.preferences)
    for (name, title, action) in [
      ("doc.on.doc", copyTip, #selector(copyImage)),
      ("xmark", tr("advanced.close") + "  Esc", #selector(closePin)),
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
  override package func draw(_ dirty: NSRect) {
    let c = NSGraphicsContext.current!.cgContext
    c.clear(bounds)
    transform.background.fill(bounds)
    if let pixels { c.draw(pixels, in: bounds) }
    if environment.agent.pinManager.selected.contains(id) {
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
        (tr("pin.drag_to_crop_esc") as NSString).draw(
          at: CGPoint(x: 4, y: 4),
          withAttributes: [.backgroundColor: NSColor.black, .foregroundColor: NSColor.white])
      }
    }
  }
  override package func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override package func mouseDown(with e: NSEvent) {
    window?.makeKey()
    window?.makeFirstResponder(self)
    if e.modifierFlags.contains(.command) {
      environment.agent.pinManager.toggle(self)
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
      environment.agent.pinManager.startDragging(self, at: NSEvent.mouseLocation)
    }
  }
  override package func mouseDragged(with e: NSEvent) {
    guard let p = cropStart else {
      environment.agent.pinManager.drag(to: NSEvent.mouseLocation)
      return
    }
    cropBox = Annotation(tool: .move, points: [p, e.locationInWindow]).box.intersection(bounds)
    needsDisplay = true
  }
  override package func mouseUp(with e: NSEvent) {
    environment.agent.pinManager.endDragging()
    if let mode = cropMode, let rect = cropBox {
      cropRegion(rect, temporary: mode == .thumbnail)
      cropMode = nil
    }
  }
  override package func scrollWheel(with e: NSEvent) {
    guard !locked, let w = window else { return }
    if e.modifierFlags.contains(.option) {
      environment.agent.pinManager.alpha(
        environment.agent.pinManager.targets(self), delta: e.scrollingDeltaY / 100)
      return
    }
    environment.agent.pinManager.changed()
    let f = exp(max(-0.2, min(0.2, e.scrollingDeltaY / 100)))
    if max(bounds.width, bounds.height) * f < 16000 && max(bounds.width, bounds.height) * f > 20 {
      w.setFrame(
        w.frame.insetBy(dx: bounds.width * (1 - f) / 2, dy: bounds.height * (1 - f) / 2),
        display: true)
    }
  }
  override package func menu(for event: NSEvent) -> NSMenu? {
    let m = NSMenu()
    let prefs = environment.preferences
    m.command(tr("advanced.copy") + Self.shortcut("copy", prefs: prefs)) { [weak self] in
      self?.copyImage()
    }
    m.command(tr("history.copy_image_and_file")) { [weak self] in
      guard let self else { return }
      Task { await self.copy(to: self.environment.pasteboard, withFile: true) }
    }
    m.command(tr("history.open_in_external_app")) { [weak self] in
      guard let self, let img = pixels,
        let target = ImageTransfer.target(preferences: environment.preferences)
      else { return }
      let dir = environment.transfersDirectory
      let prefs = environment.preferences
      Task {
        do {
          try await ImageTransfer.open(img, with: target, preferences: prefs, directory: dir)
        } catch {
          alert(error.localizedDescription)
        }
      }
    }
    m.command(tr("pin.save_as") + Self.shortcut("save", prefs: prefs)) { [weak self] in
      self?.savePin()
    }
    m.command(tr("pin.edit") + Self.shortcut("edit", prefs: prefs)) { [weak self] in
      self?.editPin()
    }
    m.command(tr("pin.crop")) { [weak self] in self?.cropMode = .permanent }
    m.addItem(.separator())
    m.command(tr("history.recognize_text_and_codes")) { [weak self] in
      guard let self, let img = pixels else { return }
      RecognitionPanel.shared.show(img, pasteboard: environment.pasteboard)
    }
    cardMenu(m)
    appearanceMenu(m)
    environment.agent.pinManager.addCommands(to: m, for: self)
    m.addItem(.separator())
    m.command(tr("pin.always_on_top"), checked: window?.level == .floating) { [weak self] in
      guard let self, let w = window else { return }
      environment.agent.pinManager.changed()
      w.level = w.level == .floating ? .normal : .floating
    }
    m.command(
      tr("pin.all_spaces"),
      checked: window?.collectionBehavior.contains(.canJoinAllSpaces) == true
    ) { [weak self] in
      guard let self else { return }
      environment.agent.pinManager.changed()
      window?.collectionBehavior.formSymmetricDifference(.canJoinAllSpaces)
    }
    m.command(tr("pin.lock"), checked: locked) { [weak self] in self?.locked.toggle() }
    m.command(tr("pin.click_through")) { [weak self] in
      guard let self else { return }
      window?.ignoresMouseEvents = true
      environment.agent.pinManager.changed()
    }
    m.addItem(.separator())
    m.command(tr("advanced.close") + Self.shortcut("close", prefs: prefs) + " / Esc") {
      [weak self] in
      self?.closePin()
    }
    return m
  }
  override package func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { .copy }
  override package func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
    environment.agent.pinInput(sender.draggingPasteboard, allowText: false) != nil
  }
}

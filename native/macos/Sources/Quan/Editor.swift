import AppKit
import CoreImage
import QuanPasteCore

struct Mark {
  var tool: Int
  var points: [CGPoint]
  var text = ""
  var box: CGRect {
    let a = points.first!
    let b = points.last!
    return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
  }
  func paint(_ c: CGContext, _ scale: CGFloat, filters: @autoclosure () -> CIContext) {
    let a = points.first!
    let b = points.last!
    let r = box
    c.setStrokeColor(NSColor.systemRed.cgColor)
    c.setLineWidth(3 * scale)
    c.setLineCap(.round)
    switch tool {
    case 1: c.stroke(r)
    case 2: c.strokeEllipse(in: r)
    case 3, 4, 5:
      c.addLines(between: tool == 5 ? points : [a, b])
      if tool == 3 {
        let t = atan2(b.y - a.y, b.x - a.x)
        for v in [t - 0.48, t + 0.48] {
          c.move(to: b)
          c.addLine(to: CGPoint(x: b.x - 14 * scale * cos(v), y: b.y - 14 * scale * sin(v)))
        }
      }
      c.strokePath()
    case 6:
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
      text.draw(
        at: a,
        withAttributes: [
          .font: NSFont.boldSystemFont(ofSize: 20 * scale), .foregroundColor: NSColor.systemRed,
        ])
      NSGraphicsContext.restoreGraphicsState()
    case 7, 8:
      guard !r.isEmpty,
        let src = c.makeImage()?.cropping(
          to: CGRect(x: r.minX, y: CGFloat(c.height) - r.maxY, width: r.width, height: r.height))
      else { return }
      let im = CIImage(cgImage: src)
      let out = im.clampedToExtent().applyingFilter(
        tool == 7 ? "CIPixellate" : "CIGaussianBlur",
        parameters: [tool == 7 ? kCIInputScaleKey : kCIInputRadiusKey: 12 * scale])
      if let part = filters().createCGImage(out, from: im.extent) { c.draw(part, in: r) }
    default:
      c.setFillColor(NSColor.black.cgColor)
      c.fill(r)
    }
  }
}
class Editor: NSView {
  // Keep filter caches only for this editing session, and only if a filter is used.
  private lazy var filters = CIContext()
  let image: CGImage, screen: CGRect, scale: CGFloat, picker: Bool
  var cursor = CGPoint.zero, start = CGPoint.zero
  var selection: CGRect?, initial: CGRect?, draft: Mark?
  var marks = [Mark](), undo = [[Mark]](), redo = [[Mark]]()
  var tool = 0, candidate = 0, moving: Int?, resizing = false
  var choices = [CGRect]()
  var edges: Edges?
  var full: CGRect { CGRect(x: 0, y: 0, width: image.width, height: image.height) }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  init(_ img: CGImage, _ frame: CGRect, _ color: Bool) {
    image = img
    screen = frame
    scale = CGFloat(img.width) / frame.width
    picker = color
    super.init(frame: CGRect(origin: .zero, size: frame.size))
    addTrackingArea(
      NSTrackingArea(
        rect: bounds,
        options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self,
        userInfo: nil))
    let loc = NSEvent.mouseLocation
    cursor = CGPoint(x: (loc.x - frame.minX) * scale, y: (loc.y - frame.minY) * scale)
    detect()
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let edges = Edges(img)
      DispatchQueue.main.async { [weak self = self] in
        self?.edges = edges
        if self?.candidate == 0 {
          self?.detect()
          self?.needsDisplay = true
        }
      }
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidMoveToWindow() { window?.makeFirstResponder(self) }
  override func mouseEntered(with event: NSEvent) {
    window?.makeKey()
    mouseMoved(with: event)
  }
  func point(_ e: NSEvent) -> CGPoint {
    let p = e.locationInWindow
    return CGPoint(
      x: Rules.shared.coordinate(position: p.x, scale: scale, bound: full.width),
      y: Rules.shared.coordinate(position: p.y, scale: scale, bound: full.height))
  }
  func detect() {
    candidate = 0
    choices = []
    let top = NSScreen.screens[0].frame.maxY
    let pos = CGPoint(x: cursor.x / scale + screen.minX, y: top - screen.minY - cursor.y / scale)
    let screen = self.screen, scale = self.scale, full = self.full
    func local(_ r: CGRect) -> CGRect {
      CGRect(
        x: (r.minX - screen.minX) * scale, y: (top - r.maxY - screen.minY) * scale,
        width: r.width * scale, height: r.height * scale
      ).integral.intersection(full)
    }
    if let (rect, pid) = app.windows.first(where: { $0.0.contains(pos) }) {
      choices.append(local(rect))
      if AXIsProcessTrusted() {
        let old = cursor
        DispatchQueue.global().async { [weak self] in
          let target = AXUIElementCreateApplication(pid)
          AXUIElementSetMessagingTimeout(target, 0.06)
          var element: AXUIElement?
          guard
            AXUIElementCopyElementAtPosition(target, Float(pos.x), Float(pos.y), &element)
              == .success, let el = element
          else { return }
          var p: CFTypeRef?
          var s: CFTypeRef?
          var origin = CGPoint.zero
          var size = CGSize.zero
          guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &p) == .success,
            AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &s) == .success,
            AXValueGetValue(p as! AXValue, .cgPoint, &origin),
            AXValueGetValue(s as! AXValue, .cgSize, &size)
          else { return }
          DispatchQueue.main.async { [weak self = self] in
            guard let self else { return }
            if self.cursor == old && self.candidate == 0 {
              let r = local(CGRect(origin: origin, size: size))
              if r.contains(old) && !self.choices.contains(r) {
                self.choices.insert(r, at: 0)
                self.needsDisplay = true
              }
            }
          }
        }
      }
    }
    if let box = edges?.box(cursor), (choices.first ?? full).contains(box) {
      choices.insert(box, at: 0)
    }
    choices.append(full)
  }
  var hover: CGRect { choices[candidate] }
  var bar: CGRect {
    let r = selection ?? hover
    let width = min(16 * 34, bounds.width)
    return CGRect(
      x: max(0, min(bounds.width - width, r.maxX / scale - width)),
      y: r.minY / scale > 48 ? r.minY / scale - 44 : min(bounds.height - 40, r.maxY / scale + 6),
      width: width, height: 38)
  }
  override func mouseMoved(with e: NSEvent) {
    cursor = point(e)
    if selection == nil { detect() }
    needsDisplay = true
  }
  override func mouseDown(with e: NSEvent) {
    guard !app.busy else { return }
    window?.makeKey()
    start = point(e)
    cursor = start
    if picker {
      copyColor()
      return
    }
    if let r = selection {
      if bar.contains(e.locationInWindow) {
        let i = Int((e.locationInWindow.x - bar.minX) / 34)
        switch i {
        case 10: back(false)
        case 11: back(true)
        case 12: finish(.pin)
        case 13: finish(.save)
        case 14: finish(.theCopy)
        case 15: app.end()
        default: tool = i
        }
        needsDisplay = true
        return
      }
      if tool > 0 && r.contains(start) {
        draft = Mark(tool: tool, points: [start])
        if tool == 6 {
          let a = NSAlert()
          let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 28))
          a.messageText = tr("文字", "Text")
          a.accessoryView = field
          a.window.initialFirstResponder = field
          a.addButton(withTitle: "OK")
          a.addButton(withTitle: tr("取消", "Cancel"))
          a.window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
          NSApp.activate(ignoringOtherApps: true)
          if a.runModal() == .alertFirstButtonReturn && !field.stringValue.isEmpty {
            draft?.text = field.stringValue
            commit()
          }
          draft = nil
        }
        return
      }
      if let i = marks.lastIndex(where: {
        $0.box.insetBy(dx: -10 * scale, dy: -10 * scale).contains(start)
      }) {
        moving = i
        undo.append(marks)
        redo = []
        return
      }
      if r.insetBy(dx: -6 * scale, dy: -6 * scale).contains(start) {
        initial = r
        resizing = !r.insetBy(dx: 6 * scale, dy: 6 * scale).contains(start)
        return
      }
      marks = []
      undo = []
      redo = []
    }
    selection = nil
    initial = .zero
  }
  override func mouseDragged(with e: NSEvent) {
    guard !app.busy else { return }
    cursor = point(e)
    let dx = cursor.x - start.x
    let dy = cursor.y - start.y
    if draft != nil {
      draft?.points.append(cursor)
    } else if let i = moving {
      marks[i].points = undo.last![i].points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
    } else if let r = initial {
      if r.isEmpty {
        selection = Mark(tool: 0, points: [start, cursor]).box
      } else if resizing {
        var a = r.origin
        var b = CGPoint(x: r.maxX, y: r.maxY)
        if abs(start.x - a.x) <= 6 * scale { a.x = cursor.x }
        if abs(start.y - a.y) <= 6 * scale { a.y = cursor.y }
        if abs(start.x - b.x) <= 6 * scale { b.x = cursor.x }
        if abs(start.y - b.y) <= 6 * scale { b.y = cursor.y }
        selection = Mark(tool: 0, points: [a, b]).box
      } else {
        selection = shift(r, dx, dy)
      }
    }
    needsDisplay = true
  }
  func shift(_ r: CGRect, _ dx: CGFloat, _ dy: CGFloat) -> CGRect {
    r.offsetBy(
      dx: min(full.maxX - r.maxX, max(-r.minX, dx)), dy: min(full.maxY - r.maxY, max(-r.minY, dy)))
  }
  func commit() {
    if let d = draft {
      undo.append(marks)
      redo = []
      marks.append(d)
      draft = nil
      needsDisplay = true
    }
  }
  override func mouseUp(with e: NSEvent) {
    if initial != nil {
      if selection?.isEmpty != false { selection = hover }
      for p in app.panels where p !== window { p.orderOut(nil) }
    }
    initial = nil
    moving = nil
    commit()
    needsDisplay = true
  }
  func back(_ forward: Bool) {
    if forward {
      if let m = redo.popLast() {
        undo.append(marks)
        marks = m
      }
    } else if let m = undo.popLast() {
      redo.append(marks)
      marks = m
    }
    needsDisplay = true
  }
  override func keyDown(with e: NSEvent) {
    guard !app.busy else { return }
    let cmd = e.modifierFlags.contains(.command)
    let sh = e.modifierFlags.contains(.shift)
    let n: CGFloat = sh ? 10 : 1
    switch Int(e.keyCode) {
    case kEscape: app.end()
    case 48:
      candidate = (candidate + (sh ? choices.count - 1 : 1)) % choices.count
      selection = nil
    case 36: finish(.theCopy)
    case 8:
      if cmd {
        finish(.theCopy)
      } else {
        copyColor(sh ? 1 : e.modifierFlags.contains(.control) ? 2 : 0)
      }
    case 1: if cmd { finish(.save) }
    case 35: finish(.pin)
    case 6: if cmd { back(sh) }
    case 51:
      if let i = marks.lastIndex(where: {
        $0.box.insetBy(dx: -12 * scale, dy: -12 * scale).contains(cursor)
      }) {
        undo.append(marks)
        marks.remove(at: i)
        redo = []
      }
    case 123...126:
      selection = shift(
        selection ?? hover, e.keyCode == 123 ? -n : e.keyCode == 124 ? n : 0,
        e.keyCode == 125 ? -n : e.keyCode == 126 ? n : 0)
    default: break
    }
    needsDisplay = true
  }
  let kEscape = 53
  private func paintMarks(in context: CGContext) {
    for mark in marks { mark.paint(context, scale, filters: filters) }
    draft?.paint(context, scale, filters: filters)
  }

  private func bitmap(for source: CGImage) -> CGContext? {
    CGContext(
      data: nil, width: source.width, height: source.height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  }

  func rendered() -> CGImage {
    if marks.isEmpty && draft == nil { return image }
    let c = bitmap(for: image)!
    c.draw(image, in: full)
    paintMarks(in: c)
    return c.makeImage()!
  }

  func crop() -> CGImage? {
    let r = (selection ?? hover).integral.intersection(full)
    guard !r.isEmpty else { return nil }
    if r == full { return rendered() }

    // Filters sample neighboring pixels. Composite those before cropping so
    // a partially selected blur or mosaic stays identical to the preview.
    let filtered = marks.contains { $0.tool == 7 || $0.tool == 8 }
      || draft?.tool == 7 || draft?.tool == 8
    let source = filtered ? rendered() : image
    let pixels = CGRect(x: r.minX, y: full.height - r.maxY, width: r.width, height: r.height)
    // A cropped CGImage can retain its entire parent, even for a tiny pin.
    guard let region = source.cropping(to: pixels), let c = bitmap(for: region) else { return nil }
    c.translateBy(x: -r.minX, y: -r.minY)
    c.draw(region, in: r)
    if !filtered { paintMarks(in: c) }
    return c.makeImage()
  }

  func finish(_ action: CaptureAction) {
    guard !app.busy, let img = crop() else { return }
    let display = NSImage(
      cgImage: img,
      size: NSSize(width: CGFloat(img.width) / scale, height: CGFloat(img.height) / scale))
    if action == .theCopy {
      NSPasteboard.general.clearContents()
      guard NSPasteboard.general.writeObjects([display]) else { return }
    }
    if action == .pin { app.pin(display) }
    let save = action == .save
    let config = Export()
    let limit = defaults.bool(forKey: "history") ? defaults.integer(forKey: "limit") : 0
    if save { app.busy = true } else { app.end() }
    Task { @MainActor in
      if save {
        do {
          _ = try await Store.shared.export(img, config)
          app.end()
        } catch {
          app.busy = false
          alert(error.localizedDescription)
          return
        }
      }
      if limit > 0 {
        do {
          try await Store.shared.add(img, limit: limit)
          NotificationCenter.default.post(name: .shotsChanged, object: nil)
        } catch { alert(error.localizedDescription) }
      }
    }
  }
  var sample: CGRect {
    CGRect(
      x: min(full.width - 1, cursor.x), y: max(0, full.height - 1 - cursor.y), width: 1, height: 1)
  }
  var hex: String {
    guard let img = image.cropping(to: sample),
      let c = NSBitmapImageRep(cgImage: img).colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB)
    else { return "" }
    let rgb =
      Int32(round(c.redComponent * 255)) << 16 | Int32(round(c.greenComponent * 255)) << 8
      | Int32(round(c.blueComponent * 255))
    return Rules.shared.color(rgb: rgb, mode: 0)
  }
  func copyColor(_ format: Int = 0) {
    guard let value = Int32(hex.dropFirst(), radix: 16) else { return }
    let s = Rules.shared.color(rgb: value, mode: Int32(format))
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
    app.end()
  }
  override func draw(_ dirty: NSRect) {
    let c = NSGraphicsContext.current!.cgContext
    c.draw(rendered(), in: bounds)
    let attrs: [NSAttributedString.Key: Any] = [
      .foregroundColor: NSColor.white,
      .font: NSFont.monospacedSystemFont(ofSize: 14, weight: .medium),
    ]
    let r = selection ?? hover
    let box = r.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
    if !picker {
      c.addRect(bounds)
      c.addRect(box)
      c.setFillColor(NSColor.black.withAlphaComponent(0.47).cgColor)
      c.fillPath(using: .evenOdd)
      c.setStrokeColor(NSColor.systemTeal.cgColor)
      c.stroke(box, width: 1)
      for x in [box.minX, box.midX, box.maxX] {
        for y in [box.minY, box.midY, box.maxY] where x != box.midX || y != box.midY {
          NSColor.white.setFill()
          CGRect(x: x - 2, y: y - 2, width: 4, height: 4).fill()
        }
      }
      let label = CGRect(
        x: min(bounds.width - 128, box.minX), y: min(bounds.height - 25, box.maxY), width: 128,
        height: 25)
      NSColor.black.setFill()
      label.fill()
      "\(Int(r.width)) × \(Int(r.height))".draw(
        at: CGPoint(x: label.minX + 5, y: label.minY + 4), withAttributes: attrs)
    }
    if selection != nil && initial == nil {
      NSColor(white: 0.12, alpha: 0.96).setFill()
      NSBezierPath(roundedRect: bar, xRadius: 9, yRadius: 9).fill()
      for (i, s) in [
        "✥", "□", "○", "↗", "╱", "✎", "T", "▦", "◌", "■", "↶", "↷", "P", "↓", "✓", "×",
      ].enumerated() {
        let x = bar.minX + CGFloat(i) * 34
        if tool == i {
          NSColor.systemBlue.setFill()
          NSBezierPath(
            roundedRect: CGRect(x: x + 2, y: bar.minY + 4, width: 30, height: 30), xRadius: 6,
            yRadius: 6
          ).fill()
        }
        s.draw(at: CGPoint(x: x + 10, y: bar.minY + 10), withAttributes: attrs)
      }
    } else {
      let x = cursor.x / scale
      let y = cursor.y / scale
      let lens = CGRect(
        x: x + 140 > bounds.width ? x - 130 : x + 18, y: max(30, min(bounds.height - 110, y - 120)),
        width: 105, height: 105)
      NSColor.black.setFill()
      lens.insetBy(dx: -2, dy: -2).offsetBy(dx: 0, dy: -24).fill()
      c.interpolationQuality = .none
      if let part = image.cropping(to: sample.insetBy(dx: -7, dy: -7)) { c.draw(part, in: lens) }
      c.setStrokeColor(NSColor.systemRed.cgColor)
      c.stroke(lens.insetBy(dx: 49, dy: 49))
      hex.draw(at: CGPoint(x: lens.minX + 15, y: lens.minY - 21), withAttributes: attrs)
    }
  }
}

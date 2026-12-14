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
  var marks = [Mark]() { didSet { composite = nil } }
  var undo = [[Mark]](), redo = [[Mark]]()
  private var composite: CGImage?
  var highlighted: Int?
  var showHint = false
  var hintTask: DispatchWorkItem?
  private var shiftAlone = false
  private var pointerInside = false
  private var copied = false
  private var copyTask: DispatchWorkItem?
  let colorMode: ColorMode
  final class ColorMode { var rgb = false }
  var tool = 0, candidate = 0, moving: Int?, resizing = false
  var choices = [CGRect]()
  var edges: Edges?
  var full: CGRect { CGRect(x: 0, y: 0, width: image.width, height: image.height) }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  init(_ img: CGImage, _ frame: CGRect, _ color: Bool, mode: ColorMode = ColorMode()) {
    colorMode = mode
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
    pointerInside = frame.contains(loc)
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
    let screen = self.screen
    let scale = self.scale
    let full = self.full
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
    let width = min(CGFloat(CaptureTool.all.count) * 34, bounds.width)
    return CGRect(
      x: max(0, min(bounds.width - width, r.maxX / scale - width)),
      y: r.minY / scale > 48 ? r.minY / scale - 44 : min(bounds.height - 40, r.maxY / scale + 6),
      width: width, height: 38)
  }
  override func mouseExited(with e: NSEvent) {
    pointerInside = false
    shiftAlone = false
    hoverButton(nil)
    needsDisplay = true
  }
  override func mouseMoved(with e: NSEvent) {
    pointerInside = true
    hoverButton(button(at: e.locationInWindow))
    cursor = point(e)
    if selection == nil { detect() }
    needsDisplay = true
  }
  override func mouseDown(with e: NSEvent) {
    guard !app.busy else { return }
    window?.makeKey()
    shiftAlone = false
    start = point(e)
    cursor = start
    if picker {
      copyColor()
      return
    }
    if let r = selection {
      if let i = button(at: e.locationInWindow) {
        performTool(i)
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
    hoverButton(button(at: e.locationInWindow))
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
  override func flagsChanged(with e: NSEvent) {
    guard !app.busy, !picker else { return }
    let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
    if e.keyCode == 56 || e.keyCode == 60 {
      if mods.isEmpty && shiftAlone {
        colorMode.rgb.toggle()
        needsDisplay = true
      }
      shiftAlone = mods == .shift && NSEvent.pressedMouseButtons == 0
    } else {
      shiftAlone = false
    }
  }
  override func keyDown(with e: NSEvent) {
    shiftAlone = false
    guard !app.busy else { return }
    let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
    let sh = mods.contains(.shift)
    let n: CGFloat = sh ? 10 : 1
    if let i = CaptureTool.index(e.keyCode, mods) {
      if i >= 10 || (barVisible && draft == nil && moving == nil) { performTool(i) }
      return
    }
    switch Int(e.keyCode) {
    case 48:
      candidate = (candidate + (sh ? choices.count - 1 : 1)) % choices.count
      selection = nil
    case 36, 76: finish(.theCopy)
    case 8:
      if (picker || canSample) && !e.isARepeat {
        if mods.isEmpty {
          copyColor()
        } else if mods == .shift {
          copyColor(1)
        } else if mods == .control {
          copyColor(2)
        }
      }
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
    hoverButton(pointerInside ? button(at: CGPoint(x: cursor.x / scale, y: cursor.y / scale)) : nil)
    needsDisplay = true
  }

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
    if draft == nil {
      if marks.isEmpty { return image }
      if let composite { return composite }
    }
    let c = bitmap(for: image)!
    c.draw(image, in: full)
    paintMarks(in: c)
    let result = c.makeImage()!
    if draft == nil { composite = result }
    return result
  }

  func crop() -> CGImage? {
    let r = (selection ?? hover).integral.intersection(full)
    guard !r.isEmpty else { return nil }
    if r == full { return rendered() }

    // Filters sample neighboring pixels. Composite those before cropping so
    // a partially selected blur or mosaic stays identical to the preview.
    let filtered =
      marks.contains { $0.tool == 7 || $0.tool == 8 }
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
    if action == .pin {
      let rect = (selection ?? hover).integral.intersection(full)
      app.pin(
        display, at: CGPoint(x: screen.minX + rect.minX / scale, y: screen.minY + rect.minY / scale)
      )
    }
    let save = action == .save
    let config = Export()
    let limit = defaults.bool(forKey: "history") ? defaults.integer(forKey: "limit") : 0
    if save { app.busy = true } else { app.end() }
    Task { @MainActor in
      if save {
        let visible = app.panels.filter { $0.isVisible }
        defer {
          if !app.panels.isEmpty {
            app.busy = false
            visible.forEach { $0.orderFrontRegardless() }
            self.window?.makeKey()
          }
        }
        do {
          visible.forEach { $0.orderOut(nil) }
          guard try await config.saveAs(img, store: .shared) != nil else { return }
          app.end()
        } catch {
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
      x: max(0, min(full.width - 1, floor(cursor.x))),
      y: max(0, min(full.height - 1, full.height - 1 - floor(cursor.y))), width: 1, height: 1)
  }
  var canSample: Bool {
    pointerInside && highlighted == nil
      && (initial != nil || (selection?.contains(cursor) ?? true))
  }
  func pixel(_ source: CGImage) -> Int32? {
    guard let img = source.cropping(to: sample), let context = bitmap(for: img),
      let bytes = context.data?.assumingMemoryBound(to: UInt8.self)
    else { return nil }
    context.draw(img, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return withExtendedLifetime(context) {
      Int32(bytes[0]) << 16 | Int32(bytes[1]) << 8 | Int32(bytes[2])
    }
  }
  func colorString(_ rgb: Int32, _ format: Int32? = nil) -> String {
    Rules.shared.color(rgb: rgb, mode: format ?? (colorMode.rgb ? 1 : 0))
  }
  func copyColor(_ format: Int32? = nil, to pb: NSPasteboard = .general) {
    guard let rgb = pixel(rendered()) else { return }
    pb.clearContents()
    guard pb.setString(colorString(rgb, format), forType: .string) else { return }
    if picker {
      app.end()
      return
    }
    copied = true
    needsDisplay = true
    copyTask?.cancel()
    let task = DispatchWorkItem { [weak self] in
      self?.copied = false
      self?.needsDisplay = true
    }
    copyTask = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: task)
  }
  func drawColor(_ source: CGImage, _ c: CGContext) {
    guard canSample, let rgb = pixel(source) else { return }
    let attrs: [NSAttributedString.Key: Any] = [
      .foregroundColor: NSColor.white,
      .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium),
    ]
    let value = colorString(rgb)
    let coord = "\(Int(sample.minX)), \(Int(sample.minY))"
    // Use a fixed 25 × 15 grid so the preview stays aligned in both formats.
    let width: CGFloat = 187
    let height: CGFloat = barVisible ? 70 : 181
    let x = cursor.x / scale
    let y = cursor.y / scale
    var rect = CGRect(
      x: max(0, x + width + 18 > bounds.width ? x - width - 18 : x + 18),
      y: max(0, min(bounds.height - height, y - height - 16)), width: width, height: height)
    if barVisible && rect.intersects(bar) {
      rect.origin.y = bar.maxY + height + 6 <= bounds.height ? bar.maxY + 6 : bar.minY - height - 6
    }
    NSColor(white: 0.08, alpha: 0.96).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
    if !barVisible {
      let lens = CGRect(x: rect.minX + 6, y: rect.minY + 70, width: 175, height: 105)
      let area = sample.insetBy(dx: -12, dy: -7)
      let clipped = area.intersection(full)
      c.interpolationQuality = .none
      if let part = source.cropping(to: clipped) {
        c.draw(
          part,
          in: CGRect(
            x: lens.minX + (clipped.minX - area.minX) * 7,
            y: lens.minY + (area.maxY - clipped.maxY) * 7, width: clipped.width * 7,
            height: clipped.height * 7))
      }
      c.setStrokeColor(NSColor.systemRed.cgColor)
      c.stroke(lens.insetBy(dx: 84, dy: 49))
    }
    let swatch = CGRect(x: rect.minX + 10, y: rect.minY + 29, width: 14, height: 14)
    NSColor(
      srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: 1
    ).setFill()
    swatch.fill()
    NSColor.white.setStroke()
    NSBezierPath(rect: swatch).stroke()
    (copied ? tr("已复制", "Copied") : coord).draw(
      at: CGPoint(x: rect.minX + 10, y: rect.minY + 47), withAttributes: attrs)
    value.draw(at: CGPoint(x: rect.minX + 30, y: rect.minY + 28), withAttributes: attrs)
    let hint =
      picker
      ? tr("C 复制 HEX    Shift+C 复制 RGB", "C Copy HEX    Shift+C Copy RGB")
      : tr("C 复制颜色    Shift 切换格式", "C Copy    Shift HEX / RGB")
    let style: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 11, weight: .medium),
      .foregroundColor: NSColor(white: 0.85, alpha: 1),
    ]
    NSColor.white.withAlphaComponent(0.2).setFill()
    CGRect(x: rect.minX + 9, y: rect.minY + 23, width: width - 18, height: 1).fill()
    hint.draw(
      at: CGPoint(x: rect.midX - hint.size(withAttributes: style).width / 2, y: rect.minY + 5),
      withAttributes: style)
  }
  override func draw(_ dirty: NSRect) {
    let c = NSGraphicsContext.current!.cgContext
    let source = rendered()
    c.draw(source, in: bounds)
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
    drawColor(source, c)
    if barVisible { drawToolbar() }
  }
}

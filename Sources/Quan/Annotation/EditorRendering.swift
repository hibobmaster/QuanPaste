import AppKit

extension Editor {
  var sample: CGRect {
    CGRect(
      x: max(0, min(full.width - 1, floor(cursor.x))),
      y: max(0, min(full.height - 1, full.height - 1 - floor(cursor.y))), width: 1, height: 1)
  }
  var canSample: Bool {
    canvas == nil && inlineText == nil && pointerInside && highlighted == nil
      && !styleLayout().contains(where: {
        $0.1.contains(CGPoint(x: cursor.x / scale, y: cursor.y / scale))
      })
      && (initial != nil || (selection?.contains(cursor) ?? true))
  }
  func pixel(_ source: CGImage) -> Int32? {
    guard let img = source.cropping(to: sample),
      let context = RenderPipeline.bitmap(img.width, img.height),
      let bytes = context.data?.assumingMemoryBound(to: UInt8.self)
    else { return nil }
    context.draw(img, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return withExtendedLifetime(context) {
      Int32(bytes[0]) << 16 | Int32(bytes[1]) << 8 | Int32(bytes[2])
    }
  }
  func colorString(_ rgb: Int32, _ format: Int32? = nil) -> String {
    Rules.color(rgb: Int(rgb), mode: Int(format ?? (colorMode.rgb ? 1 : 0)))
  }
  func copyColor(_ format: Int32? = nil, to pb: NSPasteboard? = nil) {
    let pasteboard = pb ?? environment.pasteboard
    guard let source = rendered(), let rgb = pixel(source) else { return }
    if picker, let request = environment.agent.interactive?.request {
      let code: Int32 = request.format == "rgb" ? 1 : request.format == "hsl" ? 2 : 0
      environment.agent.complete(CommandReply(colorString(rgb, code)))
      environment.agent.end()
      return
    }
    pasteboard.clearContents()
    guard pasteboard.setString(colorString(rgb, format), forType: .string) else { return }
    if picker {
      environment.agent.end()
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
    let showLens = !barVisible && !lensOptions.hidden
    let width: CGFloat = 187
    let height: CGFloat = showLens ? 181 : 70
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
    if showLens {
      let lens = CGRect(x: rect.minX + 6, y: rect.minY + 70, width: 175, height: 105)
      let zoom = lensOptions.zoom
      let area = lensOptions.sampleArea(sample)
      let clipped = area.intersection(full)
      let start = CGPoint(
        x: lens.midX - area.width * zoom / 2, y: lens.midY - area.height * zoom / 2)
      c.saveGState()
      c.clip(to: lens)
      c.interpolationQuality = .none
      if let part = source.cropping(to: clipped) {
        c.draw(
          part,
          in: CGRect(
            x: start.x + (clipped.minX - area.minX) * zoom,
            y: start.y + (area.maxY - clipped.maxY) * zoom, width: clipped.width * zoom,
            height: clipped.height * zoom))
      }
      if lensOptions.grid {
        c.setStrokeColor(NSColor.black.withAlphaComponent(0.28).cgColor)
        c.setLineWidth(0.5)
        for x in 0...Int(area.width) {
          let v = start.x + CGFloat(x) * zoom
          c.move(to: CGPoint(x: v, y: lens.minY))
          c.addLine(to: CGPoint(x: v, y: lens.maxY))
        }
        for y in 0...Int(area.height) {
          let v = start.y + CGFloat(y) * zoom
          c.move(to: CGPoint(x: lens.minX, y: v))
          c.addLine(to: CGPoint(x: lens.maxX, y: v))
        }
        c.strokePath()
      }
      c.restoreGState()
      c.setStrokeColor(NSColor.systemRed.cgColor)
      c.stroke(CGRect(x: lens.midX - zoom / 2, y: lens.midY - zoom / 2, width: zoom, height: zoom))
    }
    let swatch = CGRect(x: rect.minX + 10, y: rect.minY + 29, width: 14, height: 14)
    NSColor(
      srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: 1
    ).setFill()
    swatch.fill()
    NSColor.white.setStroke()
    NSBezierPath(rect: swatch).stroke()
    (copied ? tr("editor.copied") : coord).draw(
      at: CGPoint(x: rect.minX + 10, y: rect.minY + 47), withAttributes: attrs)
    value.draw(at: CGPoint(x: rect.minX + 30, y: rect.minY + 28), withAttributes: attrs)
    let hint =
      picker
      ? tr("editor.c_copy_hex_shift")
      : tr("editor.c_copy_shift_hex")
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
  func drawEditor(_ dirty: NSRect) {
    let c = NSGraphicsContext.current!.cgContext
    let visible = canvas?.visiblePixels ?? full
    guard let source = session.preview(visible) else {
      NSColor.black.setFill()
      bounds.fill()
      tr("editor.unable_to_render_reduce").draw(
        at: bounds.center, withAttributes: [.foregroundColor: NSColor.white])
      if barVisible { drawToolbar() }
      return
    }
    if board == .clear {
      NSColor.darkGray.setFill()
      bounds.fill()
    }
    if let canvas {
      NSColor(white: 0.11, alpha: 1).setFill()
      bounds.fill()
      c.saveGState()
      c.clip(to: canvas.viewport)
      if board == .clear {
        NSColor.darkGray.setFill()
        drawingRect.fill()
      }
    }
    let frame = visible.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale)).offsetBy(
      dx: offset.x, dy: offset.y)
    c.draw(source, in: frame)
    let attrs: [NSAttributedString.Key: Any] = [
      .foregroundColor: NSColor.white,
      .font: NSFont.monospacedSystemFont(ofSize: 14, weight: .medium),
    ]
    let r = selection ?? hover
    let box = r.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale)).offsetBy(
      dx: offset.x, dy: offset.y)
    if !picker {
      c.addRect(bounds)
      c.addRect(box)
      c.setFillColor(NSColor.black.withAlphaComponent(0.47).cgColor)
      c.fillPath(using: .evenOdd)
      c.setStrokeColor(NSColor.systemTeal.cgColor)
      c.stroke(box, width: selection == nil ? 1.5 : 1)
      if canvas == nil {
        if selection != nil {
          for x in [box.minX, box.midX, box.maxX] {
            for y in [box.minY, box.midY, box.maxY] where x != box.midX || y != box.midY {
              NSColor.white.setFill()
              CGRect(x: x - 2, y: y - 2, width: 4, height: 4).fill()
            }
          }
        }
        drawDimensionBadge(for: r, box: box, attrs: attrs)
      }
    }
    drawHandles(c)
    drawLasso(c)
    if let canvas {
      c.restoreGState()
      if !picker {
        // Draw crisp unclipped crop handles along the visible portion of the selection border
        // so tall scrolling screenshots always show grabbable side/top/bottom handles.
        let vis = box.intersection(canvas.viewport)
        if !vis.isEmpty {
          let midY = vis.midY
          let midX = vis.midX
          var handles = [CGPoint]()
          if box.minX >= canvas.viewport.minX - 1 && box.minX <= canvas.viewport.maxX + 1 {
            handles.append(CGPoint(x: box.minX, y: midY))
          }
          if box.maxX >= canvas.viewport.minX - 1 && box.maxX <= canvas.viewport.maxX + 1 {
            handles.append(CGPoint(x: box.maxX, y: midY))
          }
          if box.maxY >= canvas.viewport.minY - 1 && box.maxY <= canvas.viewport.maxY + 1 {
            handles.append(CGPoint(x: midX, y: box.maxY))
            handles.append(CGPoint(x: box.minX, y: box.maxY))
            handles.append(CGPoint(x: box.maxX, y: box.maxY))
          }
          if box.minY >= canvas.viewport.minY - 1 && box.minY <= canvas.viewport.maxY + 1 {
            handles.append(CGPoint(x: midX, y: box.minY))
            handles.append(CGPoint(x: box.minX, y: box.minY))
            handles.append(CGPoint(x: box.maxX, y: box.minY))
          }
          for h in handles {
            let dot = CGRect(x: h.x - 3, y: h.y - 3, width: 6, height: 6)
            NSColor.white.setFill()
            dot.fill()
            NSColor.systemTeal.setStroke()
            c.stroke(dot, width: 1)
          }
        }
      }
      drawHeader(canvas, region: r)
    }
    drawColor(source, c)
    drawMaskInfo()
    if barVisible {
      drawStyles()
      drawToolbar()
      drawSizeHint()
    }
  }

  private func drawDimensionBadge(
    for r: CGRect, box: CGRect, attrs: [NSAttributedString.Key: Any]
  ) {
    let sizeText = dimensions(r)
    let sizeWidth = ceil(sizeText.size(withAttributes: attrs).width)
    let height: CGFloat = 26
    let paddingX: CGFloat = 8

    var tagText: String?
    var hintText: String?
    if selection == nil {
      tagText = hoverChoice.kind.label
      if detectedChoices.count > 1 {
        hintText =
          "\(candidate + 1)/\(detectedChoices.count) " + tr("editor.scroll_tab")
      }
    }

    let tagAttrs: [NSAttributedString.Key: Any] = [
      .foregroundColor: NSColor.systemTeal.blended(withFraction: 0.35, of: .white)
        ?? NSColor.systemTeal,
      .font: NSFont.systemFont(ofSize: 12, weight: .medium),
    ]
    let hintAttrs: [NSAttributedString.Key: Any] = [
      .foregroundColor: NSColor(white: 0.78, alpha: 1),
      .font: NSFont.systemFont(ofSize: 11, weight: .regular),
    ]

    var totalWidth = paddingX * 2 + sizeWidth
    if let tagText {
      totalWidth += 8 + ceil(tagText.size(withAttributes: tagAttrs).width)
    }
    if let hintText {
      totalWidth += 8 + ceil(hintText.size(withAttributes: hintAttrs).width)
    }
    totalWidth = max(116, min(bounds.width - 8, totalWidth))

    let fitsAbove = box.maxY + 4 + height <= bounds.height
    let pillY =
      fitsAbove ? box.maxY + 4 : max(4, min(bounds.height - height - 4, box.maxY - height - 6))
    let rawX = fitsAbove ? box.minX : (box.minX + 6)
    let pillX = min(bounds.width - totalWidth - 4, max(4, rawX))
    let pill = CGRect(x: pillX, y: pillY, width: totalWidth, height: height)

    let path = NSBezierPath(roundedRect: pill, xRadius: 6, yRadius: 6)
    NSColor(white: 0.08, alpha: 0.88).setFill()
    path.fill()
    NSColor.white.withAlphaComponent(0.14).setStroke()
    path.lineWidth = 0.5
    path.stroke()

    var drawX = pill.minX + paddingX
    sizeText.draw(at: CGPoint(x: drawX, y: pill.minY + 4), withAttributes: attrs)
    drawX += sizeWidth
    if let tagText {
      drawX += 8
      tagText.draw(at: CGPoint(x: drawX, y: pill.minY + 5), withAttributes: tagAttrs)
      drawX += ceil(tagText.size(withAttributes: tagAttrs).width)
    }
    if let hintText {
      drawX += 8
      hintText.draw(at: CGPoint(x: drawX, y: pill.minY + 6), withAttributes: hintAttrs)
    }
  }
}

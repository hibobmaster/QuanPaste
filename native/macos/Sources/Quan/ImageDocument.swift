import AppKit
import CoreImage

extension CGImage {
  var pixelBounds: CGRect { CGRect(x: 0, y: 0, width: width, height: height) }
}

// Editor geometry is always in image pixels, origin at bottom left.
struct ImageDocument {
  var source: CGImage
  var scale: CGFloat = 1
  var annotations: [Annotation] = []
  var selection: CGRect?
  var full: CGRect { source.pixelBounds }
  func topLeft(_ r: CGRect) -> CGRect {
    CGRect(x: r.minX, y: full.height - r.maxY, width: r.width, height: r.height)
  }
  func screenPoint(_ p: CGPoint, in frame: CGRect) -> CGPoint {
    CGPoint(x: frame.minX + p.x / scale, y: frame.minY + p.y / scale)
  }
}

final class EditorSession {
  var document: ImageDocument { didSet { composite = nil } }
  var tool = AnnotationTool.move
  var draft: Annotation?
  var selected = Set<UUID>() { didSet { lastStyleChange = nil } }
  var lastStyleChange: TimeInterval?
  func applyStyle(
    _ style: AnnotationStyle, for tool: AnnotationTool,
    at time: TimeInterval = ProcessInfo.processInfo.systemUptime
  ) {
    let indices = document.annotations.indices.filter {
      selected.contains(document.annotations[$0].id) && document.annotations[$0].tool == tool
    }
    guard !indices.isEmpty else { return }
    if lastStyleChange.map({ time - $0 > 0.45 }) ?? true { checkpoint() }
    lastStyleChange = time
    for index in indices { document.annotations[index].style = style }
  }
  var undo = [[Annotation]](), redo = [[Annotation]]()
  let renderer = RenderPipeline()
  private var composite: CGImage?

  init(_ document: ImageDocument) { self.document = document }

  func checkpoint() {
    lastStyleChange = nil
    undo.append(document.annotations)
    if undo.count > 100 { undo.removeFirst() }
    redo.removeAll()
  }
  func commit() {
    guard let draft else { return }
    checkpoint()
    document.annotations.append(draft)
    self.draft = nil
  }
  func back(_ forward: Bool) {
    selected = []
    draft = nil
    if forward {
      guard let next = redo.popLast() else { return }
      undo.append(document.annotations)
      document.annotations = next
    } else if let previous = undo.popLast() {
      redo.append(document.annotations)
      document.annotations = previous
    }
  }
  func rendered() -> CGImage {
    if draft == nil {
      if document.annotations.isEmpty { return document.source }
      if let composite { return composite }
    }
    let result = renderer.render(document, draft: draft, region: document.full)!
    if draft == nil { composite = result }
    return result
  }
  func crop(_ region: CGRect) -> CGImage? {
    let r = region.integral.intersection(document.full)
    guard !r.isEmpty else { return nil }
    if r == document.full { return rendered() }
    // Preserve the sample neighborhood of filters cut by the crop boundary.
    if document.annotations.contains(where: { $0.tool.filtered }) || draft?.tool.filtered == true {
      return renderer.render(ImageDocument(source: rendered()), region: r)
    }
    return renderer.render(document, draft: draft, region: r)
  }
}

final class RenderPipeline {
  private lazy var filters = CIContext()
  static func bitmap(_ width: Int, _ height: Int) -> CGContext? {
    CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  }
  func render(_ document: ImageDocument, draft: Annotation? = nil, region: CGRect) -> CGImage? {
    let r = region.integral.intersection(document.full)
    // A cropped CGImage alone retains the full-screen buffer.
    guard !r.isEmpty, let region = document.source.cropping(to: document.topLeft(r)),
      let c = Self.bitmap(region.width, region.height)
    else { return nil }
    c.translateBy(x: -r.minX, y: -r.minY)
    c.draw(region, in: r)
    var marks = document.annotations
    if let draft { marks.append(draft) }
    let masks = marks.filter { $0.tool == .redact }
    func seal() { for mark in masks { mark.paint(c, document.scale, filters: filters) } }
    // Prevent a later magnifier or translucent stroke from revealing covered pixels.
    for mark in marks where mark.tool != .redact {
      if mark.tool.filtered { seal() }
      mark.paint(c, document.scale, filters: filters)
    }
    seal()
    return c.makeImage()
  }
}

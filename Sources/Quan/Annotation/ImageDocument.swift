package import AppKit
import CoreImage

package extension CGImage {
  var pixelBounds: CGRect { CGRect(x: 0, y: 0, width: width, height: height) }
}

// Editor geometry is always in image pixels, origin at bottom left.
package struct ImageDocument {
  var source: CGImage
  package var scale: CGFloat = 1
  var annotations: [Annotation] = []
  var selection: CGRect?
  package init(
    source: CGImage, scale: CGFloat = 1, annotations: [Annotation] = [], selection: CGRect? = nil
  ) {
    self.source = source
    self.scale = scale
    self.annotations = annotations
    self.selection = selection
  }
  var full: CGRect { source.pixelBounds }
  func topLeft(_ r: CGRect) -> CGRect {
    CGRect(x: r.minX, y: full.height - r.maxY, width: r.width, height: r.height)
  }
  func screenPoint(_ p: CGPoint, in frame: CGRect) -> CGPoint {
    CGPoint(x: frame.minX + p.x / scale, y: frame.minY + p.y / scale)
  }
}

package final class EditorSession {
  package var document: ImageDocument {
    didSet {
      composite = nil
      viewport = nil
    }
  }
  var tool = AnnotationTool.move
  var draft: Annotation?
  var selected = Set<UUID>() {
    didSet {
      lastStyleChange = nil
      lastNudge = nil
      if !selected.isEmpty { lastCommittedID = nil }
    }
  }
  var hiddenID: UUID? {
    didSet {
      if oldValue != hiddenID {
        composite = nil
        viewport = nil
      }
    }
  }
  var lastCommittedID: UUID?
  private var lastNudge: TimeInterval?
  func nudge(dx: CGFloat, dy: CGFloat, at time: TimeInterval = ProcessInfo.processInfo.systemUptime)
  {
    guard !selected.isEmpty else { return }
    if lastNudge.map({ time - $0 > 0.45 }) ?? true { checkpoint() }
    lastNudge = time
    for i in document.annotations.indices where selected.contains(document.annotations[i].id) {
      document.annotations[i].points = document.annotations[i].points.map {
        CGPoint(x: $0.x + dx, y: $0.y + dy)
      }
    }
  }
  var lastStyleChange: TimeInterval?
  func applyStyle(
    _ style: AnnotationStyle, for tool: AnnotationTool, targetID: UUID? = nil,
    at time: TimeInterval = ProcessInfo.processInfo.systemUptime
  ) {
    let targetIDs: Set<UUID> = !selected.isEmpty ? selected : (targetID.map { [$0] } ?? [])
    let indices = document.annotations.indices.filter {
      targetIDs.contains(document.annotations[$0].id) && document.annotations[$0].tool == tool
    }
    guard !indices.isEmpty else { return }
    if lastStyleChange.map({ time - $0 > 0.45 }) ?? true { checkpoint() }
    lastStyleChange = time
    for index in indices { document.annotations[index].style = style }
  }
  var undo = [[Annotation]](), redo = [[Annotation]]()
  let renderer = RenderPipeline()
  private var composite: CGImage?
  private var viewport: (rect: CGRect, image: CGImage)?

  package init(_ document: ImageDocument) { self.document = document }

  func checkpoint() {
    lastStyleChange = nil
    lastNudge = nil
    undo.append(document.annotations)
    if undo.count > 100 { undo.removeFirst() }
    redo.removeAll()
  }
  func commit() {
    guard let draft else { return }
    self.draft = nil
    if draft.tool == .eraser {
      lastCommittedID = nil
      let updated = document.annotations.map { $0.erased(by: draft, scale: document.scale) }
      guard updated != document.annotations else { return }
      checkpoint()
      document.annotations = updated
    } else {
      checkpoint()
      document.annotations.append(draft)
      lastCommittedID = draft.id
    }
  }
  func back(_ forward: Bool) {
    selected = []
    lastCommittedID = nil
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
  package func rendered() -> CGImage? {
    if draft == nil && hiddenID == nil {
      if document.annotations.isEmpty { return document.source }
      if let composite { return composite }
    }
    let result = renderer.render(
      document, draft: draft, region: document.full, hiddenID: hiddenID)
    if draft == nil && hiddenID == nil { composite = result }
    return result
  }
  func crop(_ region: CGRect) -> CGImage? {
    let r = region.integral.intersection(document.full)
    guard !r.isEmpty else { return nil }
    if r == document.full { return rendered() }
    return renderer.render(document, draft: draft, region: r, hiddenID: hiddenID)
  }

  func preview(_ region: CGRect) -> CGImage? {
    let r = region.integral.intersection(document.full)
    if r == document.full { return rendered() }
    if draft == nil && hiddenID == nil {
      if let viewport, viewport.rect == r { return viewport.image }
      if document.annotations.isEmpty { return document.source.cropping(to: document.topLeft(r)) }
    }
    guard let image = crop(r) else { return nil }
    if draft == nil && hiddenID == nil { viewport = (r, image) }
    return image
  }
}

package final class RenderPipeline {
  private lazy var filters = CIContext()
  package static func bitmap(_ width: Int, _ height: Int) -> CGContext? {
    guard width > 0, height > 0, width <= Int.max / 4 / height,
      let space = CGColorSpace(name: CGColorSpace.sRGB)
    else { return nil }
    return CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: space,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  }
  func render(
    _ document: ImageDocument, draft: Annotation? = nil, region: CGRect, hiddenID: UUID? = nil
  ) -> CGImage? {
    let r = region.integral.intersection(document.full)
    guard !r.isEmpty else { return nil }
    var marks =
      hiddenID.map { id in document.annotations.filter { $0.id != id } } ?? document.annotations
    if let draft {
      if draft.tool == .eraser {
        marks = marks.map { $0.erased(by: draft, scale: document.scale) }
      } else {
        marks.append(draft)
      }
    }
    // Walk backwards through dependent filters. A magnifier or blur crossing
    // the viewport needs its sample area, but not the entire long document.
    var work = r
    for mark in marks.reversed() where mark.tool.filtered {
      let area = mark.renderBounds(document.scale).intersection(document.full)
      if area.intersects(work) { work = work.union(area) }
    }
    guard let source = document.source.cropping(to: document.topLeft(work)),
      let c = Self.bitmap(source.width, source.height)
    else { return nil }
    c.translateBy(x: -work.minX, y: -work.minY)
    c.draw(source, in: work)
    let masks = marks.filter { $0.tool == .redact }
    func paint(_ mark: Annotation) {
      mark.paint(c, document.scale, origin: work.origin, filters: filters)
    }
    func seal() { for mark in masks { paint(mark) } }
    for mark in marks where mark.tool != .redact {
      if mark.tool.filtered {
        guard mark.renderBounds(document.scale).intersects(work) else { continue }
        seal()
      }
      paint(mark)
    }
    seal()
    guard let image = c.makeImage() else { return nil }
    if work == r { return image }
    // Detach the cropped image. A CGImage slice retains its parent's pixels.
    let local = r.offsetBy(dx: -work.minX, dy: -work.minY)
    return render(ImageDocument(source: image), region: local)
  }
}

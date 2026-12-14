import AppKit

// Downsample once. Search outwards from the pointer for sustained Sobel edges.
struct Edges {
  let width: Int, height: Int
  let step: CGFloat
  var map: [UInt8]
  init(_ image: CGImage) {
    step = CGFloat(max(1, image.width / 1600))
    width = Int(CGFloat(image.width) / step)
    height = Int(CGFloat(image.height) / step)
    let w = width
    let h = height
    var gray = [UInt8](repeating: 0, count: w * h)
    map = gray
    guard w > 8, h > 8 else { return }
    gray.withUnsafeMutableBytes { bytes in
      let ctx = CGContext(
        data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
      ctx?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    for y in 1..<(h - 1) {
      for x in 1..<(w - 1) {
        let i = y * w + x
        let a = Int(gray[i - w - 1])
        let b = Int(gray[i - w + 1])
        let c = Int(gray[i + w - 1])
        let d = Int(gray[i + w + 1])
        let gx = b + d - a - c + 2 * (Int(gray[i + 1]) - Int(gray[i - 1]))
        let gy = c + d - a - b + 2 * (Int(gray[i + w]) - Int(gray[i - w]))
        if abs(gx) > 110 { map[i] |= 1 }
        if abs(gy) > 110 { map[i] |= 2 }
      }
    }
  }
  func box(_ point: CGPoint) -> CGRect? {
    let x = Int(point.x / step)
    let y = height - 1 - Int(point.y / step)
    guard x >= 5, y >= 5, x < width - 5, y < height - 5 else { return nil }
    func scan(_ dx: Int, _ dy: Int) -> Int? {
      var a = x + dx * 2
      var b = y + dy * 2
      while a > 0 && b > 0 && a < width - 1 && b < height - 1 {
        var score = 0
        for k in -4...4 {
          if map[(b + k * dx) * width + a + k * dy] & (dx == 0 ? 2 : 1) != 0 { score += 1 }
        }
        if score >= 8 { return dx == 0 ? b : a }
        a += dx
        b += dy
      }
      return nil
    }
    guard let l = scan(-1, 0), let r = scan(1, 0), let t = scan(0, -1), let b = scan(0, 1),
      r - l > 14, b - t > 10
    else { return nil }
    return CGRect(x: l, y: height - 1 - b, width: r - l + 1, height: b - t + 1).applying(
      CGAffineTransform(scaleX: step, y: step))
  }
}

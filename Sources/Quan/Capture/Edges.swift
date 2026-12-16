import AppKit

// Each sample needs just two bits (vertical and horizontal Sobel thresholds).
package struct Edges {
  let width: Int, height: Int
  let step: CGFloat
  private(set) var map: [UInt8]

  init(_ image: CGImage) {
    let stride = max(1, image.width / 1600)
    step = CGFloat(stride)
    width = image.width / stride
    height = image.height / stride
    map = [UInt8](repeating: 0, count: (width * height + 3) / 4)
    guard width > 8, height > 8 else { return }
    if !readBGRA(image, stride: stride) {
      let w = width, h = height
      var gray = [UInt8](repeating: 0, count: w * h)
      gray.withUnsafeMutableBytes { bytes in
        let ctx = CGContext(
          data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
        ctx?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      }
      for y in 1..<(h - 1) {
        detect(gray, y: y, above: (y - 1) * w, center: y * w, below: (y + 1) * w)
      }
    }
  }

  private mutating func detect(_ gray: [UInt8], y: Int, above: Int, center: Int, below: Int) {
    for x in 1..<(width - 1) {
      let a = Int(gray[above + x - 1])
      let b = Int(gray[above + x + 1])
      let c = Int(gray[below + x - 1])
      let d = Int(gray[below + x + 1])
      let gx = b + d - a - c + 2 * (Int(gray[center + x + 1]) - Int(gray[center + x - 1]))
      let gy = c + d - a - b + 2 * (Int(gray[below + x]) - Int(gray[above + x]))
      let flags: UInt8 = (abs(gx) > 110 ? 1 : 0) | (abs(gy) > 110 ? 2 : 0)
      if flags != 0 {
        let i = y * width + x
        map[i / 4] |= flags << ((i % 4) * 2)
      }
    }
  }

  // Read padded ScreenCaptureKit rows directly. Only the previous two and
  // current luma rows are needed to finish the middle row of the Sobel filter.
  private mutating func readBGRA(_ image: CGImage, stride: Int) -> Bool {
    let row = image.bytesPerRow
    guard image.bitsPerComponent == 8, image.bitsPerPixel == 32,
      image.bitmapInfo.rawValue == CGBitmapInfo.byteOrder32Little.rawValue
        | CGImageAlphaInfo.premultipliedFirst.rawValue,
      image.colorSpace?.model == .rgb, row >= image.width * 4,
      let data = image.dataProvider?.data, CFDataGetLength(data) / row >= image.height
    else { return false }
    return withExtendedLifetime(data) {
      guard let pixels = CFDataGetBytePtr(data) else { return false }
      var gray = [UInt8](repeating: 0, count: 3 * width)
      for y in 0..<height {
        let line = pixels.advanced(by: (y * stride + stride / 2) * row)
        let offset = (y % 3) * width
        for x in 0..<width {
          let i = (x * stride + stride / 2) * 4
          let blue = 29 * Int(line[i])
          let green = 150 * Int(line[i + 1])
          let red = 77 * Int(line[i + 2])
          gray[offset + x] = UInt8((blue + green + red) >> 8)
        }
        if y >= 2 {
          detect(
            gray, y: y - 1, above: ((y - 2) % 3) * width,
            center: ((y - 1) % 3) * width, below: offset)
        }
      }
      return true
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
          let i = (b + k * dx) * width + a + k * dy
          let flags = map[i / 4] >> ((i % 4) * 2)
          if flags & (dx == 0 ? 2 : 1) != 0 { score += 1 }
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

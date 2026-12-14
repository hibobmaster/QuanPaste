import AppKit
import QuanPasteCore

public func smoke() async throws {
  let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: tmp) }
  let store = Store(tmp)
  guard validKeys("a,s,h,c,r") == defaultKeys else { throw CocoaError(.fileReadCorruptFile) }
  for (w, h) in [(3840, 2160), (5120, 2880)] {
    let c = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 0.5))
    c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let img = c.makeImage()!
    for (fmt, lossy) in [("PNG", false), ("JPEG", false), ("WEBP", false), ("WEBP", true)] {
      try autoreleasepool {
        let file = try Codec.save(
          img, Export(format: fmt, quality: 90, lossy: lossy, directory: tmp))
        let decoded = try Codec.read(file)
        let pixel = NSBitmapImageRep(cgImage: decoded).colorAt(x: 0, y: 0)!
        NSLog("smoke %@ %d %d alpha %f", fmt, decoded.width, decoded.height, pixel.alphaComponent)
        guard decoded.width == w, decoded.height == h,
          abs(pixel.alphaComponent - (fmt == "JPEG" ? 1 : 0.5)) < 0.02
        else { throw CocoaError(.fileReadCorruptFile) }
      }
    }
    try await store.add(img, limit: 1)
  }
  guard try await store.ids().count == 1 else { throw CocoaError(.fileReadCorruptFile) }
  try await store.trim(0)
}

// Only called from --verify-ui --measure, never during normal menu bar use.
@MainActor func measureIdle(_ stage: String, seconds: Int = 5) async {
  let samples = CaptureSession.samples
  let requests = await RecognitionService.shared.requests
  let start = ProcessInfo.processInfo.systemUptime
  let cpuStart = clock()
  try? await Task.sleep(for: .seconds(seconds))
  let elapsed = ProcessInfo.processInfo.systemUptime - start
  let cpu = 100 * Double(clock() - cpuStart) / Double(CLOCKS_PER_SEC) / elapsed
  let frames = CaptureSession.samples - samples
  let recognition = await RecognitionService.shared.requests - requests
  var usage = rusage_info_v4()
  let status = withUnsafeMutablePointer(to: &usage) {
    $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
      proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
    }
  }
  guard status == 0 else { exit(1) }
  print(
    stage, "RSS bytes", usage.ri_resident_size, "footprint bytes", usage.ri_phys_footprint,
    "elapsed s", elapsed, "CPU %", cpu, "frames", frames, "OCR", recognition)
  guard frames == 0 && recognition == 0 else { exit(1) }
}

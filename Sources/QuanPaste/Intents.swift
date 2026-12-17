import AppIntents
import Foundation
import Quan
import UniformTypeIdentifiers

struct CaptureIntent: AppIntent {
  static let title: LocalizedStringResource = "Capture with QuanPaste"
  static let openAppWhenRun: Bool = true
  func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
    let path = try await performQuanAction("capture")
    let url = URL(fileURLWithPath: path)
    defer { try? FileManager.default.removeItem(at: url) }
    let data = try Data(contentsOf: url)
    return .result(value: IntentFile(data: data, filename: url.lastPathComponent, type: .png))
  }
}
struct ColorIntent: AppIntent {
  static let title: LocalizedStringResource = "Pick a color with QuanPaste"
  static let openAppWhenRun: Bool = true
  func perform() async throws -> some IntentResult & ReturnsValue<String> {
    .result(value: try await performQuanAction("color"))
  }
}
struct PinImageIntent: AppIntent {
  static let title: LocalizedStringResource = "Pin an image with QuanPaste"
  static let openAppWhenRun: Bool = true
  @Parameter(title: "Image") var input: IntentFile
  func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try input.data.write(to: file, options: .withoutOverwriting)
    defer { try? FileManager.default.removeItem(at: file) }
    _ = try await performQuanAction("pin", file: file)
    return .result(value: input)
  }
}
struct TextIntent: AppIntent {
  static let title: LocalizedStringResource = "Recognize text with QuanPaste"
  static let openAppWhenRun: Bool = true
  @Parameter(title: "Image") var input: IntentFile?
  func perform() async throws -> some IntentResult & ReturnsValue<String> {
    guard let input else { return .result(value: try await performQuanAction("ocr")) }
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try input.data.write(to: file, options: .withoutOverwriting)
    defer { try? FileManager.default.removeItem(at: file) }
    return .result(value: try await performQuanAction("ocr", file: file))
  }
}

// Opt into system Stop and timeout notifications on SDKs that support them.
// The underlying task also observes Swift cancellation on macOS 14 and later.
@available(macOS 26.4, *)
extension CaptureIntent: CancellableIntent {}
@available(macOS 26.4, *)
extension ColorIntent: CancellableIntent {}
@available(macOS 26.4, *)
extension TextIntent: CancellableIntent {}

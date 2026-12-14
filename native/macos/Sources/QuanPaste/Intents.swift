import AppIntents
import Foundation
import Quan
import UniformTypeIdentifiers

struct CaptureIntent: AppIntent {
  static var title: LocalizedStringResource = "Capture with QuanPaste"
  static var openAppWhenRun: Bool = true
  func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
    let path = try await performQuanAction("capture")
    return .result(value: IntentFile(fileURL: URL(fileURLWithPath: path), type: .png))
  }
}
struct ColorIntent: AppIntent {
  static var title: LocalizedStringResource = "Pick a color with QuanPaste"
  static var openAppWhenRun: Bool = true
  func perform() async throws -> some IntentResult & ReturnsValue<String> {
    .result(value: try await performQuanAction("color"))
  }
}
struct PinImageIntent: AppIntent {
  static var title: LocalizedStringResource = "Pin an image with QuanPaste"
  static var openAppWhenRun: Bool = true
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
  static var title: LocalizedStringResource = "Recognize text with QuanPaste"
  static var openAppWhenRun: Bool = true
  @Parameter(title: "Image") var input: IntentFile?
  func perform() async throws -> some IntentResult & ReturnsValue<String> {
    guard let input else { return .result(value: try await performQuanAction("ocr")) }
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try input.data.write(to: file, options: .withoutOverwriting)
    defer { try? FileManager.default.removeItem(at: file) }
    return .result(value: try await performQuanAction("ocr", file: file))
  }
}

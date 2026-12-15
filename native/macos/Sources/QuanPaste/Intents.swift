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

// Opt into system Stop and timeout notifications on SDKs that support them.
// The underlying task also observes Swift cancellation on macOS 14 and later.
#if compiler(>=6.3)
  @available(macOS 26.4, *)
  extension CaptureIntent: CancellableIntent {}
  @available(macOS 26.4, *)
  extension ColorIntent: CancellableIntent {}
  @available(macOS 26.4, *)
  extension TextIntent: CancellableIntent {}
#endif

// Execute each actual handler with isolated inputs. This tests the return value
// types and application bridge, independently of the Shortcuts system catalog.
@MainActor func checkAppIntent(_ name: String, _ source: URL) async throws {
  let file = IntentFile(fileURL: source, type: .png)
  let failure = CocoaError(.fileReadCorruptFile)
  switch name {
  case "ocr":
    let action = TextIntent()
    action.input = file
    guard try await action.perform().value?.contains("8355") == true else { throw failure }
  case "pin":
    let action = PinImageIntent()
    action.input = file
    guard try await action.perform().value?.data == file.data else { throw failure }
  case "color":
    guard try await ColorIntent().perform().value == "#FFFFFF" else { throw failure }
  case "capture":
    guard let data = try await CaptureIntent().perform().value?.data,
      data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10])
    else { throw failure }
  default: throw failure
  }
}

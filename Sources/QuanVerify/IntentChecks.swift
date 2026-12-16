import AppIntents
import Foundation
import Quan
import UniformTypeIdentifiers

@MainActor func checkVerificationIntent(_ name: String, _ source: URL) async throws {
  let file = IntentFile(fileURL: source, type: .png)
  let failure = CocoaError(.fileReadCorruptFile)
  switch name {
  case "ocr":
    let result = try await performQuanAction("ocr", file: file.fileURL)
    guard result.contains("8355") else { throw failure }
  case "pin":
    let inputFile = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try file.data.write(to: inputFile, options: .withoutOverwriting)
    defer { try? FileManager.default.removeItem(at: inputFile) }
    _ = try await performQuanAction("pin", file: inputFile)
  case "color":
    let color = try await performQuanAction("color")
    guard color == "#FFFFFF" else { throw failure }
  case "capture":
    let path = try await performQuanAction("capture")
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    guard data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else { throw failure }
  default:
    throw failure
  }
}

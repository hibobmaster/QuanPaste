// swift-tools-version: 6.4
import Foundation
import PackageDescription

let webpFramework = URL(fileURLWithPath: #filePath)
  .deletingLastPathComponent()
  .appendingPathComponent("build/webp/CWebP.xcframework")
if !FileManager.default.fileExists(atPath: webpFramework.path) {
  try? FileHandle.standardError.write(
    contentsOf: Data(
      """
      error: Missing build/webp/CWebP.xcframework.
      Run 'make bootstrap' (or 'bash packaging/macos/webp.sh') before running swift build/test or opening in Xcode.

      """.utf8))
}

let settings: [SwiftSetting] = [
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("InternalImportsByDefault"),
  .enableUpcomingFeature("ImmutableWeakCaptures"),
  .treatAllWarnings(as: .error),
]

let package = Package(
  name: "QuanPaste",
  defaultLocalization: "en",
  platforms: [.macOS(.v14)],
  targets: [
    .binaryTarget(name: "CWebP", path: "build/webp/CWebP.xcframework"),
    .target(
      name: "Quan",
      dependencies: ["CWebP"],
      resources: [.process("Resources")],
      swiftSettings: settings),
    .target(name: "QuanVerification", dependencies: ["Quan"], swiftSettings: settings),
    .executableTarget(name: "QuanPaste", dependencies: ["Quan"], swiftSettings: settings),
    .executableTarget(
      name: "QuanVerify", dependencies: ["Quan", "QuanVerification"], swiftSettings: settings),
    .testTarget(
      name: "QuanTests", dependencies: ["Quan", "QuanVerification"], swiftSettings: settings),
  ])

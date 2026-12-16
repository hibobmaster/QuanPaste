// swift-tools-version: 6.4
import Foundation
import PackageDescription

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().standardizedFileURL.path
let webp = root + "/build/webp/libwebp-1.6.0"
let settings: [SwiftSetting] = [
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("InternalImportsByDefault"),
  .enableUpcomingFeature("ImmutableWeakCaptures"),
  .treatAllWarnings(as: .error),
  .unsafeFlags(["-Osize"], .when(configuration: .release)),
]
let links: [LinkerSetting] = [
  .unsafeFlags([
    webp + "/src/.libs/libwebp.a",
    webp + "/sharpyuv/.libs/libsharpyuv.a", "-Xlinker", "-dead_strip",
  ])
]
let package = Package(
  name: "QuanPaste", platforms: [.macOS(.v14)],
  targets: [
    .systemLibrary(name: "CWebP"),
    .target(name: "Quan", dependencies: ["CWebP"], swiftSettings: settings, linkerSettings: links),
    .executableTarget(name: "QuanPaste", dependencies: ["Quan"], swiftSettings: settings),
    .testTarget(name: "QuanTests", dependencies: ["Quan"], swiftSettings: settings),
  ])

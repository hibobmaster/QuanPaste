// swift-tools-version: 5.10
import Foundation
import PackageDescription

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(
  "../.."
).standardizedFileURL.path
let framework = root + "/shared/build/bin/macosArm64/releaseFramework"
let webp = root + "/build/webp/libwebp-1.6.0"
let settings: [SwiftSetting] = [
  .unsafeFlags(["-F", framework]), .unsafeFlags(["-Osize"], .when(configuration: .release)),
]
let links: [LinkerSetting] = [
  .unsafeFlags([
    "-F", framework, "-framework", "QuanPasteCore", webp + "/src/.libs/libwebp.a",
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

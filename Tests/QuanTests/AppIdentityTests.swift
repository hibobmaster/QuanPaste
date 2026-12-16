import XCTest

@testable import Quan

final class AppIdentityTests: XCTestCase {
  func testResolvePrefersBundleIdentifierOverEnvironmentAndDefault() {
    let resolved = AppIdentity.resolve(
      bundleIdentifier: "com.example.custom",
      environment: ["QUANPASTE_BUNDLE_ID": "com.example.env"]
    )
    XCTAssertEqual(resolved, "com.example.custom")
  }

  func testResolveFallsBackToEnvironmentWhenBundleIdentifierMissingOrEmpty() {
    XCTAssertEqual(
      AppIdentity.resolve(
        bundleIdentifier: nil,
        environment: ["QUANPASTE_BUNDLE_ID": "com.example.env"]
      ),
      "com.example.env"
    )
    XCTAssertEqual(
      AppIdentity.resolve(
        bundleIdentifier: "",
        environment: ["QUANPASTE_BUNDLE_ID": "com.example.env"]
      ),
      "com.example.env"
    )
  }

  func testResolveFallsBackToDefaultWhenBothMissingOrEmpty() {
    XCTAssertEqual(
      AppIdentity.resolve(bundleIdentifier: nil, environment: [:]),
      AppIdentity.defaultBundleIdentifier
    )
    XCTAssertEqual(
      AppIdentity.resolve(bundleIdentifier: "", environment: ["QUANPASTE_BUNDLE_ID": ""]),
      AppIdentity.defaultBundleIdentifier
    )
  }

  func testStripVerifySuffix() {
    XCTAssertEqual(
      AppIdentity.stripVerifySuffix("com.example.quanpaste.verify"),
      "com.example.quanpaste"
    )
    XCTAssertEqual(
      AppIdentity.stripVerifySuffix("com.example.quanpaste"),
      "com.example.quanpaste"
    )
  }
}

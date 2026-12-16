import Foundation

package enum AppIdentity {
  package static let defaultBundleIdentifier = "com.bobmaster.quanpaste"

  package static var bundleIdentifier: String {
    resolve(
      bundleIdentifier: Bundle.main.bundleIdentifier,
      environment: ProcessInfo.processInfo.environment
    )
  }

  package static var baseBundleIdentifier: String {
    stripVerifySuffix(bundleIdentifier)
  }

  package static func resolve(
    bundleIdentifier: String?,
    environment: [String: String] = [:]
  ) -> String {
    if let id = bundleIdentifier, !id.isEmpty {
      return id
    }
    if let env = environment["QUANPASTE_BUNDLE_ID"], !env.isEmpty {
      return env
    }
    return defaultBundleIdentifier
  }

  package static func stripVerifySuffix(_ identifier: String) -> String {
    identifier.hasSuffix(".verify") ? String(identifier.dropLast(".verify".count)) : identifier
  }
}

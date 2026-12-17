import SwiftUI
import XCTest

@testable import Quan

final class SettingsTests: XCTestCase {
  func testStoredSizeIncludesThumbnails() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(root)
    let id = UUID().uuidString
    for thumbnail in [false, true] {
      let file = try await store.file(id, thumbnail)
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(count: thumbnail ? 20 : 300).write(to: file)
    }
    let bytes = try await store.storedBytes([id])
    XCTAssertEqual(bytes, 320)
    let missing = try? await store.storedBytes([id, UUID().uuidString])
    XCTAssertNil(missing)
  }

  @MainActor func testShortcutChangesInIsolatedDefaults() throws {
    let suite = UUID().uuidString
    let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { prefs.removePersistentDomain(forName: suite) }
    let manager = HotKeyManager()
    manager.register = { _, _ in true }
    manager.unregister = { _ in }
    manager.apply(defaultKeys, prefs: prefs)
    for action in ShortcutAction.allCases.prefix(5) {
      let i = action.rawValue
      for key in [try XCTUnwrap(Shortcut.recorded(18, [.control, .shift])), "OFF", defaultKeys[i]] {
        var keys = defaultKeys
        keys[i] = key
        manager.apply(keys, only: i, prefs: prefs)
        XCTAssertEqual(prefs.stringArray(forKey: "keys"), keys)
        XCTAssertEqual(manager.count, key == "OFF" ? 4 : 5)
      }
    }
    let preset = ["F1", "F3", "H", "C", "R"]
    manager.apply(preset, prefs: prefs)
    XCTAssertEqual(Array(manager.values.prefix(5)), preset)
    manager.apply(defaultKeys, prefs: prefs)
    XCTAssertEqual(manager.values, ActionRegistry.baseline)
  }

  @MainActor func testTabSizes() async throws {
    _ = NSApplication.shared
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let window = NSWindow(
      contentRect: NSRect(x: 40, y: 250, width: 540, height: 200),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let store = Store(root)
    let suite = UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    let app = AppEnvironment.current.agent
    prefs.set(
      AppEnvironment.current.picturesPath + String(repeating: "/Long folder", count: 12) + "/Final",
      forKey: "path")
    for dark in [false, true] {
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      prefs.set(dark ? "WEBP" : "PNG", forKey: "format")
      prefs.set("LOSSY", forKey: "mode")
      prefs.set(dark ? 37 : 100, forKey: "limit")
      var heights = [CGFloat]()

      let view = Preferences(
        fit: { [weak window] in window?.fitPreferences($0) }, store: store, screen: dark,
        access: !dark)
      let host = NSHostingView(rootView: view.defaultAppStorage(prefs))
      let initial = host.intrinsicContentSize.height
      host.sizingOptions = []
      window.contentView = host
      window.fitPreferences(initial)
      window.orderBack(nil)
      try await Task.sleep(for: .milliseconds(100))
      func click(_ x: Int, _ y: Int) throws {
        let point = NSPoint(x: x, y: Int(host.bounds.height) - y)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          let event = try XCTUnwrap(
            NSEvent.mouseEvent(
              with: type, location: point, modifierFlags: [],
              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
              context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
          window.sendEvent(event)
        }
      }
      for section in view.titles.indices {
        if section > 0 { try click(60 + section * 84, 40) }
        try await Task.sleep(for: .milliseconds(350))
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.bounds.width, 540)
        XCTAssertGreaterThan(host.bounds.height, 140)
        XCTAssertLessThan(host.bounds.height, 550)
        try checkViewSnapshot(host, "settings-\(section)-" + (dark ? "dark" : "light"))
        heights.append(host.bounds.height)
        if section == 3 {
          try click(480, 103)
          try await Task.sleep(for: .milliseconds(100))
          XCTAssertEqual(prefs.object(forKey: "history") as? Bool, false)
          try click(480, 103)
          try await Task.sleep(for: .milliseconds(100))
          XCTAssertTrue(prefs.bool(forKey: "history"))
        }
        if section == 1 {
          for action in ShortcutAction.allCases.prefix(5) {
            try click(420, 103 + action.rawValue * 43)
            try await Task.sleep(for: .milliseconds(40))
            XCTAssertNotNil(app.hotkeys.recording)
            let escape = try XCTUnwrap(
              NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                isARepeat: false, keyCode: 53))
            NSApp.sendEvent(escape)
            XCTAssertNil(app.hotkeys.recording)
          }
        }
      }
      window.contentView = nil
      for i in 1..<heights.count { XCTAssertNotEqual(heights[i], heights[i - 1]) }
      XCTAssertEqual(ceil(initial), heights[0])
      XCTAssertGreaterThan(heights[1], heights[0] + 50)
      XCTAssertGreaterThan(heights[3], heights[0])
    }
  }

  @MainActor func testPrivacyStateMatrix() async throws {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 40, y: 250, width: Preferences.width, height: 200),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }

    let states: [(name: String, dark: Bool, granted: Bool, redactionCount: Int)] = [
      ("privacy-all-granted-light", false, true, 10),
      ("privacy-all-ungranted-light", false, false, 0),
      ("privacy-all-granted-dark", true, true, 10),
      ("privacy-all-ungranted-dark", true, false, 0),
    ]
    for state in states {
      window.appearance = NSAppearance(named: state.dark ? .darkAqua : .aqua)
      let view = Preferences(
        fit: { [weak window] in window?.fitPreferences($0) },
        section: 4,
        screen: state.granted,
        access: state.granted,
        posting: state.granted,
        redactionCount: state.redactionCount
      )
      let host = NSHostingView(rootView: view.defaultAppStorage(AppEnvironment.current.preferences))
      let initial = host.intrinsicContentSize.height
      host.sizingOptions = []
      window.contentView = host
      window.fitPreferences(initial)
      window.orderBack(nil)
      try await Task.sleep(for: .milliseconds(120))
      host.layoutSubtreeIfNeeded()
      XCTAssertEqual(host.bounds.width, Preferences.width)
      XCTAssertGreaterThan(host.bounds.height, 300)
      XCTAssertLessThan(host.bounds.height, 550)
      try checkViewSnapshot(host, state.name)
      window.contentView = nil
    }
  }

  func testAboutMetadataFallbackAndBundleLoading() throws {
    let missing = AboutMetadata(infoDictionary: nil)
    XCTAssertEqual(missing.version, "dev")
    XCTAssertEqual(missing.build, "unknown")
    XCTAssertNotEqual(missing.version, "1.0.0")
    XCTAssertNotEqual(missing.build, "10")
    XCTAssertTrue(missing.versionSummary.contains("dev (Build unknown)"))

    let empty = AboutMetadata(infoDictionary: [
      "CFBundleShortVersionString": "   \n",
      "CFBundleVersion": "",
    ])
    XCTAssertEqual(empty.version, "dev")
    XCTAssertEqual(empty.build, "unknown")

    let custom = AboutMetadata(infoDictionary: [
      "CFBundleShortVersionString": " 2.3.4 ",
      "CFBundleVersion": "42",
    ])
    XCTAssertEqual(custom.version, "2.3.4")
    XCTAssertEqual(custom.build, "42")
    XCTAssertTrue(custom.versionSummary.contains("2.3.4 (Build 42)"))

    XCTAssertEqual(
      AboutMetadata.repositoryURL.absoluteString,
      "https://github.com/hibobmaster/QuanPaste"
    )
    XCTAssertEqual(
      AboutMetadata.issuesURL.absoluteString,
      "https://github.com/hibobmaster/QuanPaste/issues"
    )
    XCTAssertNil(missing.websiteURL)
    XCTAssertNil(missing.resolvedPrivacyURL(languageCode: "en"))
    XCTAssertEqual(missing.homepageURL, AboutMetadata.repositoryURL)
    XCTAssertEqual(missing.supportURL, AboutMetadata.issuesURL)

    let configuredSite = AboutMetadata(infoDictionary: [
      "QPWebsiteURL": "https://quanpaste.example.com/",
      "QPSupportURL": "https://quanpaste.example.com/support",
    ])
    XCTAssertEqual(configuredSite.homepageURL.absoluteString, "https://quanpaste.example.com/")
    XCTAssertEqual(configuredSite.homepageSubtitle, "quanpaste.example.com")
    XCTAssertEqual(
      configuredSite.resolvedPrivacyURL(languageCode: "zh-Hans")?.absoluteString,
      "https://quanpaste.example.com/zh-Hans/privacy.html"
    )
    XCTAssertEqual(configuredSite.supportURL.absoluteString, "https://quanpaste.example.com/support")

    let insecureIgnored = AboutMetadata(infoDictionary: [
      "QPWebsiteURL": "http://insecure.example.com",
      "QPPrivacyPolicyURL": "file:///tmp/privacy.html",
    ])
    XCTAssertNil(insecureIgnored.websiteURL)
    XCTAssertNil(insecureIgnored.privacyPolicyURL)

    let bundleURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("AboutTest-\(UUID().uuidString).bundle", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: bundleURL) }
    let contentsURL = bundleURL.appendingPathComponent("Contents", isDirectory: true)
    let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)
    try FileManager.default.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

    let plist: [String: Any] = [
      "CFBundleIdentifier": "com.bobmaster.quanpaste.test",
      "CFBundlePackageType": "BNDL",
      "CFBundleShortVersionString": "1.2.3",
      "CFBundleVersion": "99",
    ]
    let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    try plistData.write(to: contentsURL.appendingPathComponent("Info.plist"))
    try "MIT Test License".write(
      to: resourcesURL.appendingPathComponent("LICENSE"), atomically: true, encoding: .utf8)
    try "BSD-3-Clause WebP Test License".write(
      to: resourcesURL.appendingPathComponent("WebP-LICENSE"), atomically: true, encoding: .utf8)

    let testBundle = try XCTUnwrap(Bundle(url: bundleURL))
    let loaded = AboutMetadata(bundle: testBundle)
    XCTAssertEqual(loaded.version, "1.2.3")
    XCTAssertEqual(loaded.build, "99")
    XCTAssertEqual(loaded.licenseText, "MIT Test License")
    XCTAssertEqual(loaded.webpLicenseText, "BSD-3-Clause WebP Test License")
  }

  @MainActor func testAboutTabWithNoticesLayout() async throws {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 40, y: 250, width: Preferences.width, height: 200),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }

    let metadata = AboutMetadata(
      infoDictionary: ["CFBundleShortVersionString": "1.0.0", "CFBundleVersion": "10"],
      licenseText: "MIT License",
      webpLicenseText: "Copyright (c) 2010, Google Inc. All rights reserved."
    )
    for dark in [false, true] {
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      let view = Preferences(
        fit: { [weak window] in window?.fitPreferences($0) },
        aboutInfo: metadata,
        section: 5
      )
      let host = NSHostingView(rootView: view.defaultAppStorage(AppEnvironment.current.preferences))
      let initial = host.intrinsicContentSize.height
      host.sizingOptions = []
      window.contentView = host
      window.fitPreferences(initial)
      window.orderBack(nil)
      try await Task.sleep(for: .milliseconds(120))
      host.layoutSubtreeIfNeeded()
      XCTAssertEqual(host.bounds.width, Preferences.width)
      XCTAssertGreaterThan(host.bounds.height, 200)
      XCTAssertLessThan(host.bounds.height, 550)
      try checkViewSnapshot(host, "about-notices-" + (dark ? "dark" : "light"))
      window.contentView = nil
    }
  }
}

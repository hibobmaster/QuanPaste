import AppKit

package enum AutoScrollAccess: Equatable, Sendable {
  case granted
  case missingAccessibility
  case needsPostEventRelaunch
}

enum PrivacyPane: String, Sendable {
  case screen = "Privacy_ScreenCapture"
  case accessibility = "Privacy_Accessibility"

  #if QUAN_SANDBOX
    static let supportsAX = false
  #else
    static let supportsAX = true
  #endif

  static var accessibilityTrusted: Bool {
    supportsAX && AXIsProcessTrusted()
  }

  var url: URL {
    URL(string: "x-apple.systempreferences:com.apple.preference.security?" + rawValue)!
  }

  var section: String {
    switch self {
    case .screen: return tr("privacy.screen_system_audio_recording")
    case .accessibility:
      if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
        return tr("privacy.device_control_and_data")
      }
      return tr("privacy.accessibility")
    }
  }

  @MainActor func open() {
    if !NSWorkspace.shared.open(url) {
      alert(
        tr("privacy.go_to_system_settings", section))
    }
  }

  @MainActor func prompt() {
    let dialog = NSAlert()
    switch self {
    case .screen:
      dialog.messageText = tr("privacy.screen_recording_access_required")
      dialog.informativeText = tr("privacy.to_capture_screenshots_and", section)
    case .accessibility:
      dialog.messageText = tr("privacy.enable_control_selection_and")
      dialog.informativeText = tr("privacy.enable_quanpaste_in_if", section)
    }
    dialog.addButton(withTitle: tr("privacy.open_system_settings"))
    dialog.addButton(withTitle: tr("privacy.not_now")).keyEquivalent = "\u{1b}"
    NSApp.activate(ignoringOtherApps: true)
    if dialog.runModal() == .alertFirstButtonReturn { open() }
  }

  @MainActor private static var postEventProbeGranted = false
  private static let requestedPostEventKey = "didRequestPostEventAccess"

  /// `CGPreflightPostEventAccess()` can remain stuck returning `false` in-process after
  /// `CGRequestPostEventAccess()` has been called, even once Accessibility / Device Control
  /// and Data Access is granted. Once permission has been granted or explicitly requested,
  /// probe WindowServer live with a transient active `CGEventTap` (which checks
  /// `kTCCServicePostEvent` in `tccd` without relying on the stale preflight cache).
  @MainActor static func hasPostEventAccess(
    preferences: UserDefaults = AppEnvironment.current.preferences
  ) -> Bool {
    #if !QUAN_SANDBOX
      _ = preferences
    #endif
    if CGPreflightPostEventAccess() {
      postEventProbeGranted = true
      return true
    }
    #if QUAN_SANDBOX
      guard AXIsProcessTrusted() || preferences.bool(forKey: requestedPostEventKey) else {
        postEventProbeGranted = false
        return false
      }
    #else
      guard PrivacyPane.accessibilityTrusted else {
        postEventProbeGranted = false
        return false
      }
    #endif
    if postEventProbeGranted { return true }
    let mask = CGEventMask(1) << CGEventType.scrollWheel.rawValue
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask,
        callback: { _, _, event, _ in Unmanaged.passUnretained(event) },
        userInfo: nil)
    else { return false }
    CFMachPortInvalidate(tap)
    postEventProbeGranted = true
    return true
  }

  @MainActor static func requestEventAccess(
    preferences: UserDefaults = AppEnvironment.current.preferences
  ) {
    #if !QUAN_SANDBOX
      _ = preferences
    #endif
    #if QUAN_SANDBOX
      if !hasPostEventAccess(preferences: preferences) {
        let alreadyRequested = preferences.bool(forKey: requestedPostEventKey)
        preferences.set(true, forKey: requestedPostEventKey)
        if CGRequestPostEventAccess() {
          postEventProbeGranted = true
          return
        }
        if !alreadyRequested { return }
      }
    #endif
    PrivacyPane.accessibility.open()
  }

  @MainActor static func canInterceptEvents(
    preferences: UserDefaults = AppEnvironment.current.preferences
  ) -> Bool {
    #if QUAN_SANDBOX
      hasPostEventAccess(preferences: preferences)
    #else
      _ = preferences
      return accessibilityTrusted
    #endif
  }

  @MainActor static func autoScrollAccess(
    preferences: UserDefaults = AppEnvironment.current.preferences
  ) -> AutoScrollAccess {
    #if QUAN_SANDBOX
      if hasPostEventAccess(preferences: preferences) { return .granted }
      return AXIsProcessTrusted() ? .needsPostEventRelaunch : .missingAccessibility
    #else
      guard PrivacyPane.accessibilityTrusted else {
        postEventProbeGranted = false
        return .missingAccessibility
      }
      return hasPostEventAccess(preferences: preferences) ? .granted : .needsPostEventRelaunch
    #endif
  }

  @MainActor static func hasAutoScrollAccess(
    preferences: UserDefaults = AppEnvironment.current.preferences
  ) -> Bool {
    autoScrollAccess(preferences: preferences) == .granted
  }

  @MainActor
  @discardableResult
  static func promptAutoScrollAccess(
    _ access: AutoScrollAccess? = nil, environment: AppEnvironment = .current
  ) -> Bool {
    let access = access ?? autoScrollAccess(preferences: environment.preferences)
    guard access != .granted else { return false }
    let section = PrivacyPane.accessibility.section
    let dialog = NSAlert()
    switch access {
    case .granted:
      return false
    case .missingAccessibility:
      dialog.messageText = tr("privacy.permission_required_for_auto", section)
      dialog.informativeText = tr("privacy.enable_quanpaste_in_system", section)
      dialog.addButton(withTitle: tr("privacy.open_system_settings"))
      dialog.addButton(withTitle: tr("privacy.keep_manual")).keyEquivalent = "\u{1b}"
      NSApp.activate(ignoringOtherApps: true)
      guard dialog.runModal() == .alertFirstButtonReturn else { return false }
      requestEventAccess(preferences: environment.preferences)
      return true
    case .needsPostEventRelaunch:
      dialog.messageText = tr("privacy.relaunch_required_for_auto")
      dialog.informativeText = tr("privacy.is_enabled_but_macos", section)
      dialog.addButton(withTitle: tr("privacy.relaunch_quanpaste"))
      dialog.addButton(withTitle: tr("privacy.open_system_settings"))
      dialog.addButton(withTitle: tr("privacy.keep_manual")).keyEquivalent = "\u{1b}"
      NSApp.activate(ignoringOtherApps: true)
      switch dialog.runModal() {
      case .alertFirstButtonReturn:
        environment.agent.channel = nil
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
          Task { @MainActor in
            NSApp.terminate(nil)
          }
        }
        return true
      case .alertSecondButtonReturn:
        PrivacyPane.accessibility.open()
        return true
      default:
        return false
      }
    }
  }
}

package import OSLog

package enum Log {
  package static let subsystem = AppIdentity.bundleIdentifier

  package static let app = Logger(subsystem: subsystem, category: "app")
  package static let capture = Logger(subsystem: subsystem, category: "capture")
  package static let scroll = Logger(subsystem: subsystem, category: "scroll")
  package static let history = Logger(subsystem: subsystem, category: "history")
  package static let ipc = Logger(subsystem: subsystem, category: "ipc")
  package static let ocr = Logger(subsystem: subsystem, category: "ocr")
  package static let pin = Logger(subsystem: subsystem, category: "pin")
  package static let export = Logger(subsystem: subsystem, category: "export")
  package static let shortcuts = Logger(subsystem: subsystem, category: "shortcuts")
}

package struct LaunchArguments: Sendable {
  package enum Mode: Sendable, Equatable { case application, command }
  package static let current = Self(Array(CommandLine.arguments.dropFirst()))
  package let mode: Mode
  package let values: [String]

  package init(_ arguments: [String]) {
    func isDefault(_ flag: String) -> Bool {
      flag.hasPrefix("-Apple") || flag.hasPrefix("-NS")
    }
    var args = arguments[...]
    while let first = args.first {
      if first.hasPrefix("-psn_") {
        args = args.dropFirst()
      } else if isDefault(first) {
        args = args.dropFirst()
        if let value = args.first, !value.hasPrefix("--"), !value.hasPrefix("-psn_"),
          !isDefault(value)
        {
          args = args.dropFirst()
        }
      } else {
        break
      }
    }
    values = Array(args)
    mode = args.isEmpty ? .application : .command
  }
}

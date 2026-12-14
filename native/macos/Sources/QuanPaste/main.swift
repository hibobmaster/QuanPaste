import Foundation
import Quan

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--test" {
  try await smoke()
  print("OK")
} else if args.first == "--scroll-fixture" {
  try runScrollFixture()
} else if args.first == "--verify-workflow" || args.isEmpty || args.first == "--verify-ui"
  || args.first == "--measure"
  || args.first?.hasPrefix("-psn_") == true || args.first?.hasPrefix("-Apple") == true
  || args.first?.hasPrefix("-NS") == true
{
  runApplication(verifyIntent: checkAppIntent)
} else {
  exit(await runCommandLine(args))
}

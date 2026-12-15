import Foundation
import Quan

let launch = LaunchArguments.current
switch launch.mode {
case .smoke:
  try await smoke()
  print("OK")
case .fixture:
  try runScrollFixture()
case .application, .ui, .workflow:
  runApplication(verifyIntent: checkAppIntent)
case .command, .verificationCommand:
  exit(await runCommandLine(launch.values))
}

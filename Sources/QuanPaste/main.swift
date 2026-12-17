import Foundation
import Quan

#if QUAN_SANDBOX_TEST
  if let mode = CommandLine.arguments.dropFirst().first,
    ["--sandbox-pick", "--sandbox-reopen"].contains(mode)
  {
    try SandboxWorkflow.folder(pick: mode == "--sandbox-pick")
    exit(0)
  }
  if CommandLine.arguments.dropFirst() == ["--sandbox-check"] {
    try await checkSandbox()
    exit(0)
  }
#endif

let launch = LaunchArguments.current
switch launch.mode {
case .application:
  runApplication()
case .command:
  exit(await runCommandLine(launch.values))
}

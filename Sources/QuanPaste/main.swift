import Foundation
import Quan

let launch = LaunchArguments.current
switch launch.mode {
case .application:
  runApplication()
case .command:
  exit(await runCommandLine(launch.values))
}

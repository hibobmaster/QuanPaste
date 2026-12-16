import Foundation
import Quan
import QuanVerification

let launch = VerificationLaunchArguments.current
if launch.isolated {
  VerificationScope.installScope()
}

switch launch.mode {
case .smoke:
  try await smoke()
  print("OK")
case .fixture:
  try runScrollFixture()
case .ui, .workflow:
  runVerificationApplication(verifyIntent: checkVerificationIntent)
case .verificationCommand, .command:
  exit(await runVerificationCommandLine(launch.values))
case .application:
  FileHandle.standardError.write(
    Data(
      "QuanVerify requires a verification flag (--test, --scroll-fixture, --verify-workflow, --verify-ui, --verify-command).\n"
        .utf8))
  exit(2)
}

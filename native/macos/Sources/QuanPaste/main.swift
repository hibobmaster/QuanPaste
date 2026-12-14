import Foundation
import Quan

if CommandLine.arguments.contains("--test") {
  try await smoke()
  print("OK")
} else {
  runApplication()
}

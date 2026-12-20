// LaunchOptions.swift. Parses launch arguments that open the app straight into demo mode.
//   -demoScenario <coldStart|idle|driving|overheating|lowVoltage|disconnection>
//   -skipOnboarding   (accepted; the app has no onboarding screen, so it is a no-op marker)
// Also accepts the UserDefaults style `-demoScenario=value`.
import Foundation
import PIDDecoding

struct LaunchOptions: Equatable, Sendable {
    var demoScenario: Scenario?
    var skipOnboarding = false
    /// `-openGaugePicker`: present the gauge picker after the demo session starts.
    var openGaugePicker = false

    /// True when demo launch args are present: no BLE, no notification permission prompt.
    var isDemoLaunch: Bool { demoScenario != nil }

    static func parse(_ arguments: [String]) -> LaunchOptions {
        var options = LaunchOptions()
        var i = 0
        while i < arguments.count {
            let arg = arguments[i]
            if arg == "-skipOnboarding" {
                options.skipOnboarding = true
            } else if arg == "-openGaugePicker" {
                options.openGaugePicker = true
            } else if arg == "-demoScenario" {
                if i + 1 < arguments.count, let s = Scenario(rawValue: arguments[i + 1]) {
                    options.demoScenario = s
                    i += 1
                }
            } else if arg.hasPrefix("-demoScenario="),
                      let s = Scenario(rawValue: String(arg.dropFirst("-demoScenario=".count))) {
                options.demoScenario = s
            }
            i += 1
        }
        return options
    }

    static let current = LaunchOptions.parse(ProcessInfo.processInfo.arguments)
}

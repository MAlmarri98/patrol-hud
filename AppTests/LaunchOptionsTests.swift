// LaunchOptionsTests.swift. Pure argument parsing.
import Testing
import PIDDecoding
@testable import PatrolHUD

struct LaunchOptionsTests {
    @Test func noArgumentsMeansNormalLaunch() {
        let o = LaunchOptions.parse(["PatrolHUD"])
        #expect(o.demoScenario == nil)
        #expect(!o.isDemoLaunch)
        #expect(!o.skipOnboarding)
    }

    @Test func parsesScenarioAndSkipOnboarding() {
        let o = LaunchOptions.parse(["PatrolHUD", "-skipOnboarding", "-demoScenario", "overheating"])
        #expect(o.demoScenario == .overheating)
        #expect(o.skipOnboarding)
        #expect(o.isDemoLaunch)
    }

    @Test func parsesEveryScenario() {
        for s in Scenario.allCases {
            #expect(LaunchOptions.parse(["-demoScenario", s.rawValue]).demoScenario == s)
        }
    }

    @Test func parsesEqualsForm() {
        #expect(LaunchOptions.parse(["-demoScenario=lowVoltage"]).demoScenario == .lowVoltage)
    }

    @Test func parsesOpenGaugePicker() {
        #expect(!LaunchOptions.parse(["PatrolHUD"]).openGaugePicker)
        let o = LaunchOptions.parse(["PatrolHUD", "-demoScenario", "driving", "-openGaugePicker"])
        #expect(o.openGaugePicker)
        #expect(o.demoScenario == .driving)
    }

    @Test func unknownOrMissingValueIsIgnored() {
        #expect(LaunchOptions.parse(["-demoScenario", "bogus"]).demoScenario == nil)
        #expect(LaunchOptions.parse(["-demoScenario"]).demoScenario == nil)
    }
}

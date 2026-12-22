// DashboardOrientationTests.swift. The rules table of PLAN 12.2.
import Testing
@testable import VehicleState

@Suite struct DashboardOrientationTests {
    private static let both: Set<ScreenOrientation> = [.landscape(.left), .landscape(.right)]
    private static let all: Set<ScreenOrientation> = [.portrait, .landscape(.left), .landscape(.right)]
    private static let sides: [ScreenSide] = [.left, .right]

    private func plan(_ s: DashboardOrientation, active: Bool = true, actual: ScreenOrientation,
                      device: Bool = false, releasing: Bool = false) -> OrientationPlan {
        .make(s, dashboardActive: active, actual: actual, deviceIsSideways: device, releasing: releasing)
    }

    private static var settings: [DashboardOrientation] {
        DashboardOrientation.Mode.allCases.flatMap { mode in
            sides.flatMap { side in
                [false, true].map { DashboardOrientation(mode: mode, side: side, sideFixed: $0) }
            }
        }
    }

    @Test func automaticWithoutReleasingNeverRequests() {
        for actual in Self.all {
            for device in [false, true] {
                let p = plan(DashboardOrientation(), actual: actual, device: device)
                #expect(p == OrientationPlan(allowed: Self.all, request: nil))
            }
        }
    }

    @Test func notActiveBehavesAsAutomatic() {
        for s in Self.settings {
            for actual in Self.all {
                for device in [false, true] {
                    for releasing in [false, true] {
                        let p = plan(s, active: false, actual: actual, device: device, releasing: releasing)
                        #expect(p.allowed == Self.all)
                        #expect(p == plan(DashboardOrientation(), actual: actual, device: device,
                                          releasing: releasing))
                    }
                }
            }
        }
    }

    @Test func releasingFollowsThePhone() {
        for active in [false, true] {
            let s = DashboardOrientation(mode: active ? .automatic : .sideways)
            for side in Self.sides {
                #expect(plan(s, active: active, actual: .landscape(side), releasing: true).request == [.portrait])
                #expect(plan(s, active: active, actual: .landscape(side), device: true, releasing: true).request == nil)
            }
            #expect(plan(s, active: active, actual: .portrait, device: true, releasing: true).request == Self.both)
            #expect(plan(s, active: active, actual: .portrait, releasing: true).request == nil)
        }
    }

    @Test func upright() {
        let s = DashboardOrientation(mode: .upright)
        for device in [false, true] {
            #expect(plan(s, actual: .portrait, device: device) == OrientationPlan(allowed: [.portrait]))
            for side in Self.sides {
                #expect(plan(s, actual: .landscape(side), device: device)
                        == OrientationPlan(allowed: [.portrait], request: [.portrait]))
            }
        }
    }

    @Test func sidewaysNotFixed() {
        for side in Self.sides {
            let s = DashboardOrientation(mode: .sideways, side: side)
            #expect(plan(s, actual: .portrait)
                    == OrientationPlan(allowed: Self.both, request: [.landscape(side)]))
            #expect(plan(s, actual: .portrait, device: true)
                    == OrientationPlan(allowed: Self.both, request: Self.both))
            for shown in Self.sides {
                for device in [false, true] {
                    #expect(plan(s, actual: .landscape(shown), device: device) == OrientationPlan(allowed: Self.both))
                }
            }
        }
    }

    @Test func sidewaysFixed() {
        for side in Self.sides {
            let s = DashboardOrientation(mode: .sideways, side: side, sideFixed: true)
            let only: Set<ScreenOrientation> = [.landscape(side)]
            for device in [false, true] {
                #expect(plan(s, actual: .portrait, device: device) == OrientationPlan(allowed: only, request: only))
                #expect(plan(s, actual: .landscape(side.opposite), device: device)
                        == OrientationPlan(allowed: only, request: only))
                #expect(plan(s, actual: .landscape(side), device: device) == OrientationPlan(allowed: only))
            }
        }
    }

    @Test func requestIsAlwaysAllowed() {
        for s in Self.settings {
            for active in [false, true] {
                for actual in Self.all {
                    for device in [false, true] {
                        for releasing in [false, true] {
                            let p = plan(s, active: active, actual: actual, device: device, releasing: releasing)
                            #expect(!p.allowed.isEmpty)
                            if let request = p.request {
                                #expect(!request.isEmpty && request.isSubset(of: p.allowed))
                            }
                        }
                    }
                }
            }
        }
    }

    @Test func choosingKeepsSideAndClearsFixed() {
        let s = DashboardOrientation(mode: .sideways, side: .left, sideFixed: true)
        for mode in DashboardOrientation.Mode.allCases {
            #expect(s.choosing(mode) == DashboardOrientation(mode: mode, side: .left, sideFixed: false))
        }
    }

    @Test func turnedRound() {
        for side in Self.sides {
            let s = DashboardOrientation(side: side)
            for actual in [nil, ScreenOrientation.portrait] {
                #expect(s.turnedRound(from: actual)
                        == DashboardOrientation(mode: .sideways, side: side.opposite, sideFixed: true))
            }
            for shown in Self.sides {
                let once = s.turnedRound(from: .landscape(shown))
                #expect(once == DashboardOrientation(mode: .sideways, side: shown.opposite, sideFixed: true))
                #expect(once.turnedRound(from: .landscape(once.side)).side == shown)
            }
        }
    }
}

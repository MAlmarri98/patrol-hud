import Foundation
import Testing
import PIDDecoding
import ELM327
@testable import VehicleState

@Suite struct DashboardPollPlannerTests {
    private let layout: [MetricKey] = [.standard(.coolant), .standard(.voltage), ConsultIIMetrics.fuelEconomy.key,
                                       .standard(.stft1)]
    private let alerts: [MetricKey] = [.standard(.coolant), .standard(.maf)]
    private func widget(_ s: WidgetSource, _ style: WidgetStyle) -> DashboardWidget {
        var w = DashboardWidget(suggestedFor: s)
        w.style = style
        return w
    }
    private func plan(_ c: PollContext, _ w: [DashboardWidget], refused: Set<UInt16> = []) -> ConsultPollPlan {
        DashboardPollPlanner.consult(c, layoutKeys: layout, alertKeys: alerts, widgets: w, refused: refused)
    }
    private var before: (fast: [UInt16], slow: [UInt16]) {
        ConsultIIMetrics.pollPlan(layoutKeys: layout, alertKeys: alerts)
    }

    @Test func page1IsUnchangedWhilePage2IsHidden() {
        let all = WidgetCatalogue.sources(profile: .nissanConsultII, customPIDs: [])
        let numbers = plan(.main, all.map { widget($0, .number) })
        #expect(numbers == ConsultPollPlan(fast: before.fast, slow: before.slow))
        #expect(plan(.main, []) == numbers)

        let graphs = plan(.main, all.map { widget($0, .graph) })
        #expect(graphs.fast == before.fast)
        #expect(graphs.slow == before.slow)
        #expect(graphs.requestsPerCycle == numbers.requestsPerCycle)
        #expect(!graphs.background.isEmpty)
        #expect(Set(graphs.background).count == graphs.background.count)
        #expect(Set(graphs.background).isDisjoint(with: before.fast + before.slow))
        #expect(graphs.backgroundPerSecond <= 0.5)
    }

    @Test func page2ReadsItsOwnSourcesAndTheAlerts() {
        let trim = ConsultIIMetrics.consultID(for: .standard(.stft1))!
        #expect(before.slow.contains(trim))
        let timing = ConsultIIMetrics.selectable.map(\.key).first {
            guard let id = ConsultIIMetrics.consultID(for: $0) else { return false }
            return !(before.fast + before.slow).contains(id)
        }!
        let id = ConsultIIMetrics.consultID(for: timing)!
        let p = plan(.extra, [widget(.metric(timing), .number)])
        #expect(p.slow.contains(id) || p.fast.contains(id))
        #expect(!(p.fast + p.slow).contains(trim))
        #expect((p.fast + p.slow).contains(0x1101))
        #expect((p.fast + p.slow).contains(ConsultIIMetrics.consultID(for: .standard(.maf))!))
        #expect(p.background.isEmpty)

        let refused = plan(.extra, [widget(.metric(timing), .number)], refused: [id, 0x1101])
        #expect(!(refused.fast + refused.slow).contains(id))
        #expect((refused.fast + refused.slow).contains(0x1101))
    }

    @Test func accelerationWinsAndPlanReturns() {
        let w = [widget(.phone(.speed), .number), widget(.metric(.standard(.voltage)), .graph)]
        for page2 in [false, true] {
            func now(testing: Bool) -> ConsultPollPlan {
                plan(.resolve(testRunning: testing, page2Selected: page2, dashboardOnScreen: true, foreground: true), w)
            }
            let old = now(testing: false)
            #expect(now(testing: true) == ConsultPollPlan(fast: [0x1102], slow: [], timed: [0x1101]))
            #expect(now(testing: false) == old)
        }
        #expect(PollContext.resolve(testRunning: false, page2Selected: true, dashboardOnScreen: false, foreground: true) == .main)
        #expect(PollContext.resolve(testRunning: false, page2Selected: true, dashboardOnScreen: true, foreground: false) == .main)
    }

    @Test func roundTime() {
        let p = ConsultPollPlan(fast: [1, 2, 3], slow: [4, 5, 6, 7, 8])
        #expect(p.roundSeconds(requestsPerSecond: 10) == 2)
        #expect(p.roundSeconds(requestsPerSecond: nil) == nil)
        #expect(ConsultPollPlan(fast: [1], slow: [], background: [9]).roundSeconds(requestsPerSecond: 0.05) == nil)
    }
}

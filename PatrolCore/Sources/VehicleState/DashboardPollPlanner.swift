// DashboardPollPlanner.swift. Which Consult ids are read for the visible dashboard page (PLAN 11.7).
// Page 1 keeps exactly the lists it had before page 2 existed, so RPM and speed never get slower.
import Foundation
import PIDDecoding
import ELM327

public enum PollContext: Sendable, Equatable {
    /// Page 1, another tab, or the app in the background.
    case main
    /// Page 2 on screen.
    case extra
    /// Acceleration test: speed only. Always wins.
    case acceleration

    public static func resolve(testRunning: Bool, page2Selected: Bool, dashboardOnScreen: Bool,
                               foreground: Bool) -> PollContext {
        if testRunning { return .acceleration }
        return page2Selected && dashboardOnScreen && foreground ? .extra : .main
    }
}

public struct ConsultPollPlan: Sendable, Equatable {
    public var fast: [UInt16]
    public var slow: [UInt16]
    public var timed: [UInt16]
    public var background: [UInt16]

    public init(fast: [UInt16], slow: [UInt16], timed: [UInt16] = [], background: [UInt16] = []) {
        self.fast = fast
        self.slow = slow
        self.timed = timed
        self.background = background
    }

    public var requestsPerCycle: Int { fast.count + (slow.isEmpty ? 0 : 1) }

    public var backgroundPerSecond: Double {
        background.isEmpty ? 0
            : Double(background.count) / ConsultIISession.backgroundInterval(count: background.count)
    }

    /// Seconds until every slow id was read once, at the measured request rate.
    public func roundSeconds(requestsPerSecond: Double?) -> Double? {
        guard let rate = requestsPerSecond, rate > backgroundPerSecond else { return nil }
        return Double(max(slow.count, 1) * requestsPerCycle) / (rate - backgroundPerSecond)
    }
}

public enum DashboardPollPlanner {
    /// - Parameters:
    ///   - layoutKeys: page 1 gauges and tiles.
    ///   - alertKeys: always read (alert rules and the fuel totals).
    ///   - widgets: page 2, empty when it does not exist.
    ///   - refused: ids the ECU does not answer; dropped from page 2 additions only.
    public static func consult(_ context: PollContext, layoutKeys: [MetricKey], alertKeys: [MetricKey],
                               widgets: [DashboardWidget], refused: Set<UInt16>) -> ConsultPollPlan {
        switch context {
        case .acceleration:
            return ConsultPollPlan(fast: [0x1102], slow: [], timed: [0x1101])
        case .main:
            let page1 = ConsultIIMetrics.pollPlan(layoutKeys: layoutKeys, alertKeys: alertKeys)
            let graphs = keys(of: widgets.filter { $0.style == .graph })
            let wanted = ConsultIIMetrics.pollPlan(layoutKeys: graphs)
            let known = Set(page1.fast + page1.slow).union(refused)
            return ConsultPollPlan(fast: page1.fast, slow: page1.slow,
                                   background: (wanted.fast + wanted.slow).filter { !known.contains($0) })
        case .extra:
            let base = ConsultIIMetrics.pollPlan(layoutKeys: [], alertKeys: alertKeys)
            let always = Set(base.fast + base.slow)
            let page2 = ConsultIIMetrics.pollPlan(layoutKeys: keys(of: widgets), alertKeys: alertKeys)
            let fast = page2.fast.filter { base.fast.contains($0) || !refused.contains($0) }
            let slow = (page2.slow + base.slow.filter { !page2.slow.contains($0) })
                .filter { !fast.contains($0) && (always.contains($0) || !refused.contains($0)) }
            return ConsultPollPlan(fast: fast, slow: slow)
        }
    }

    /// Vehicle keys behind the widgets. Fuel rate and trip fuel need the same ids as fuel economy.
    public static func keys(of widgets: [DashboardWidget]) -> [MetricKey] {
        var out: [MetricKey] = []
        for w in widgets {
            let key: MetricKey? = switch w.source {
            case .metric(let key): key
            case .fuelRate, .trip(.fuelUsed), .trip(.average): ConsultIIMetrics.fuelEconomy.key
            case .trip, .phone, .unknown: nil
            }
            if let key, !out.contains(key) { out.append(key) }
        }
        return out
    }
}

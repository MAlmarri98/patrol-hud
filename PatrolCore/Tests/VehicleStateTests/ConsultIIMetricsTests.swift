import Testing
import Foundation
import PIDDecoding
import ELM327
@testable import VehicleState

/// Confirmed Consult II formulas (client numbers, engine idling, checked against Car Scanner) and the
/// pure mapping that feeds the dashboard reducer in Consult mode.
@Suite struct ConsultIIMetricsTests {
    private func v(_ id: UInt16, _ raw: Int) -> Double? { ConsultIICandidates.candidate(for: id).value(raw) }
    private func near(_ a: Double?, _ b: Double) -> Bool { abs((a ?? .nan) - b) < 1e-9 }

    @Test func confirmedFormulasMatchClientNumbers() {
        #expect(near(v(0x1201, 69), 862.5))      // RPM x12.5
        #expect(near(v(0x1101, 129), 79))        // coolant raw - 50
        #expect(near(v(0x1103, 175), 14.0))      // battery x0.08
        #expect(near(v(0x1204, 330), 1.65))      // MAF V x0.005
        #expect(near(v(0x1123, 95), -5))         // STFT B1 raw - 100
        #expect(near(v(0x1124, 95), -5))         // STFT B2 raw - 100
        #expect(near(v(0x1209, 868), 8.68))      // MAF g/s x0.01 (not injection)
        #expect(near(v(0x1102, 0), 0))           // speed raw x2
        #expect(near(v(0x1102, 30), 60))
        #expect(near(v(0x1102, 72), 144))
    }

    @Test func clientPairsBatch2() {
        let pairs: [(UInt16, Int, Double)] = [
            (0x1206, 342, 3.42), (0x1207, 343, 3.43),
            (0x1208, 12629, 12629.0 / 2048.0), (0x121B, 9175, 9175.0 / 2048.0), (0x121C, 11346, 11346.0 / 2048.0),
            (0x1209, 868, 8.68),
            (0x120D, 101, 0.505), (0x120E, 102, 0.51), (0x120F, 138, 0.69), (0x1210, 123, 0.615),
            (0x1221, 276, 1.38), (0x1222, 294, 1.47),
            (0x1125, 93, -7), (0x1126, 94, -6), (0x1147, 75, -25), (0x1148, 125, 25),
            (0x1150, 11, 110), (0x110D, 66, 825),
        ]
        for (id, raw, want) in pairs {
            let got = v(id, raw)
            #expect(near(got, want), "\(String(id, radix: 16)) raw \(raw) -> \(String(describing: got))")
            #expect(ConsultIICandidates.candidate(for: id).confidence == .confirmed, "\(String(id, radix: 16))")
        }
        // Client display rounding (2 dp).
        #expect(abs((v(0x1208, 12629) ?? 0) - 6.17) < 0.005)
        #expect(abs((v(0x121B, 9175) ?? 0) - 4.48) < 0.005)
        #expect(abs((v(0x121C, 11346) ?? 0) - 5.54) < 0.005)
    }

    @Test func mafIsStandardMAFNotInjection() {
        #expect(ConsultIIMetrics.key(for: 0x1209) == .standard(.maf))
        #expect(ConsultIIMetrics.consultID(for: .standard(.maf)) == 0x1209)
        #expect(ConsultIICandidates.candidate(for: 0x1209).unit == "g/s")
        #expect(!ConsultIIMetrics.extras.contains { $0.name.lowercased().contains("injection b1") })
        #expect(!ConsultIIMetrics.extras.contains { $0.id.uuidString == "C0A50117-0000-4000-8000-000000001209" })
        #expect(ConsultIIMetrics.supported.supports(0x10))
    }

    @Test func selectableListing() {
        let list = ConsultIIMetrics.selectable
        let keys = list.map(\.key)
        #expect(Set(keys).count == keys.count)
        for k: MetricKey in [.standard(.rpm), .standard(.speed), .standard(.coolant), .standard(.voltage),
                             .standard(.maf), .standard(.stft1), .standard(.ltft1)] {
            #expect(keys.contains(k), "\(k)")
        }
        for x in ConsultIIMetrics.extras { #expect(keys.contains(x.key), "\(x.name)") }
        let ids = Set(list.map(\.consultID))
        for id: UInt16 in [0x1204, 0x1221, 0x1222, 0x1124, 0x1126, 0x1147, 0x1148, 0x1206, 0x1207, 0x1208,
                           0x121B, 0x121C, 0x120D, 0x120E, 0x120F, 0x1210, 0x110D, 0x1150,
                           0x1118, 0x1119, 0x1108, 0x1110] {
            #expect(ids.contains(id), "\(String(id, radix: 16))")
        }
        // No raw-only ids (bit flags, static, unknown) are selectable.
        for id: UInt16 in [0x1302, 0x1300, 0x1100, 0x1106, 0x112D, 0x112E] { #expect(!ids.contains(id)) }
        // Every selectable id has a numeric conversion and maps back.
        for s in list {
            #expect(ConsultIICandidates.candidate(for: s.consultID).value(100) != nil, "\(s.name)")
            #expect(ConsultIIMetrics.key(for: s.consultID) == s.key)
            #expect(ConsultIIMetrics.consultID(for: s.key) == s.consultID)
        }
        #expect(ConsultIIMetrics.providedKeys == keys + ConsultIIMetrics.derived.map(\.key))
    }

    @Test func unconfirmedLabelling() {
        for s in ConsultIIMetrics.selectable {
            if s.confidence == .unconfirmed {
                #expect(s.name.contains("(unconfirmed)"), "\(s.name)")
            } else {
                #expect(!s.name.contains("(unconfirmed)"), "\(s.name)")
            }
        }
        let unconfirmed = ConsultIIMetrics.selectable.filter { $0.confidence == .unconfirmed }.map(\.consultID)
        #expect(Set(unconfirmed) == [0x1118, 0x1119, 0x1108, 0x1110])
    }

    @Test func pollPlanOnlyShownValues() {
        // Nothing selected, no alerts: only the fixed RPM / speed gauge.
        let none = ConsultIIMetrics.pollPlan(layoutKeys: [])
        #expect(none.fast == [0x1201, 0x1102])
        #expect(none.slow.isEmpty)
        func key(_ id: UInt16) -> MetricKey { ConsultIIMetrics.key(for: id) ?? .standard(.load) }
        // Selected values in layout order; duplicates, rpm/speed and unmapped keys skipped; no cap.
        let layout: [MetricKey] = [key(0x1206), key(0x1207), key(0x1208), key(0x120D), key(0x1150), key(0x1118),
                                   .standard(.rpm), .standard(.load), key(0x1206), key(0x1209), key(0x1123),
                                   key(0x1125)]
        let plan = ConsultIIMetrics.pollPlan(layoutKeys: layout)
        #expect(plan.fast == [0x1201, 0x1102])
        #expect(plan.slow == [0x1206, 0x1207, 0x1208, 0x120D, 0x1150, 0x1118, 0x1209, 0x1123, 0x1125])
        // Alert metrics are added only when alert rules exist for them.
        let alertKeys: [MetricKey] = AlertSettings.defaults.rules.map { $0.metric }
        let withAlerts = ConsultIIMetrics.pollPlan(layoutKeys: [key(0x1209)], alertKeys: alertKeys)
        #expect(withAlerts.slow == [0x1209, 0x1101, 0x1103])
        let noAlerts = ConsultIIMetrics.pollPlan(layoutKeys: [key(0x1209)], alertKeys: [])
        #expect(noAlerts.slow == [0x1209])
        let shown = ConsultIIMetrics.pollPlan(layoutKeys: [.standard(.coolant)], alertKeys: alertKeys)
        #expect(shown.slow == [0x1101, 0x1103])
        // Round-robin: rpm + speed every cycle, one other per cycle.
        #expect(ConsultIISession.pollIDs(cycle: 0, fast: withAlerts.fast, slow: withAlerts.slow, once: [])
                == [0x1201, 0x1102, 0x1209])
        #expect(ConsultIISession.pollIDs(cycle: 1, fast: withAlerts.fast, slow: withAlerts.slow, once: [])
                == [0x1201, 0x1102, 0x1101])
        #expect(ConsultIISession.pollIDs(cycle: 5, fast: withAlerts.fast, slow: withAlerts.slow, once: [])
                == [0x1201, 0x1102, 0x1103])
    }

    @Test func confidenceLevels() {
        func level(_ id: UInt16) -> ConsultIIConfidence { ConsultIICandidates.candidate(for: id).confidence }
        for id: UInt16 in [0x1201, 0x1101, 0x1103, 0x1204, 0x1123, 0x1124, 0x1209] {
            #expect(level(id) == .confirmed)
        }
        #expect(level(0x1102) == .confirmed)
        #expect(level(0x110D) == .confirmed)
        for id: UInt16 in [0x1118, 0x1119, 0x1108, 0x1110] { #expect(level(id) == .unconfirmed) }
        #expect(ConsultIICandidates.candidate(for: 0x1123).label == "Short fuel trim B1")
    }

    @Test func mappingOnlyTrustedIDs() {
        #expect(ConsultIIMetrics.key(for: 0x1201) == .standard(.rpm))
        #expect(ConsultIIMetrics.key(for: 0x1101) == .standard(.coolant))
        #expect(ConsultIIMetrics.key(for: 0x1103) == .standard(.voltage))
        #expect(ConsultIIMetrics.key(for: 0x1102) == .standard(.speed))
        #expect(ConsultIIMetrics.key(for: 0x1123) == .standard(.stft1))
        #expect(ConsultIIMetrics.key(for: 0x1124) == ConsultIIMetrics.stft2.key)
        #expect(ConsultIIMetrics.key(for: 0x1204) == ConsultIIMetrics.mafVoltage.key)
        #expect(ConsultIIMetrics.key(for: 0x1209) == .standard(.maf))
        #expect(ConsultIIMetrics.key(for: 0x1125) == .standard(.ltft1))
        #expect(ConsultIIMetrics.key(for: 0x110D) != nil)
        #expect(ConsultIIMetrics.key(for: 0x1118) != nil)   // selectable, labelled "(unconfirmed)"
        for id: UInt16 in [0x1302, 0x1300, 0x1106, 0x112D] { #expect(ConsultIIMetrics.key(for: id) == nil) }
        for id in ConsultIIMetrics.fastIDs + ConsultIIMetrics.alertIDs {
            #expect(ConsultIICandidates.candidate(for: id).confidence != .unconfirmed)
        }
        let s = ConsultIIMetrics.supported
        #expect(s.supports(0x0C) && s.supports(0x05) && s.supports(0x42) && s.supports(0x0D) && s.supports(0x06))
        #expect(s.supports(0x10) && s.supports(0x07))
        #expect(!s.supports(0x04) && !s.supports(0x0F))
    }

    @Test func samplesDedupAndSkipBadRows() {
        let t0 = Date(timeIntervalSince1970: 1000)
        let rows = [
            ConsultIIRow(id: 0x1201, label: "", candidateValue: 862.5, unit: "rpm", lastUpdate: t0, status: "ok"),
            ConsultIIRow(id: 0x1302, label: "", candidateValue: 450, unit: "", lastUpdate: t0, status: "ok"),
            ConsultIIRow(id: 0x1101, label: "", candidateValue: nil, unit: "C", lastUpdate: t0, status: "ok"),
            ConsultIIRow(id: 0x1103, label: "", candidateValue: 14, unit: "V", lastUpdate: t0, status: "no reply"),
            ConsultIIRow(id: 0x1102, label: "", candidateValue: 0, unit: "km/h", lastUpdate: nil, status: "ok"),
        ]
        var seen: [UInt16: Date] = [:]
        let first = ConsultIIMetrics.samples(from: rows, lastSeen: &seen)
        #expect(first == [Sample(key: .standard(.rpm), value: 862.5, date: t0)])
        let again = ConsultIIMetrics.samples(from: rows, lastSeen: &seen)
        #expect(again.isEmpty)
        var next = rows
        next[0].lastUpdate = t0.addingTimeInterval(1)
        let third = ConsultIIMetrics.samples(from: next, lastSeen: &seen)
        #expect(third.count == 1)
    }

    @Test func stateMappingAndReducer() {
        #expect(ConsultIIMetrics.sessionState(.idle) == .idle)
        #expect(ConsultIIMetrics.sessionState(.connecting) == .connecting)
        #expect(ConsultIIMetrics.sessionState(.running) == .polling)
        #expect(ConsultIIMetrics.sessionState(.failed("x")) == .idle)

        let t0 = Date(timeIntervalSince1970: 1000)
        var reducer = VehicleStateReducer()
        reducer.apply(.state(ConsultIIMetrics.sessionState(.running)))
        reducer.apply(.sample(Sample(key: .standard(.rpm), value: 862.5, date: t0)))
        reducer.apply(.sample(Sample(key: ConsultIIMetrics.mafVoltage.key, value: 1.65, date: t0)))
        let snap = reducer.snapshot(now: t0.addingTimeInterval(0.5), alerts: [])
        #expect(snap.reading(.standard(.rpm)).value == 862.5)
        #expect(snap.reading(ConsultIIMetrics.mafVoltage.key).value == 1.65)
        #expect(snap.reading(.standard(.load)).value == nil) // not provided by Consult: "--"
        let stale = reducer.snapshot(now: t0.addingTimeInterval(3), alerts: [])
        #expect(stale.reading(.standard(.rpm)).value == nil) // standard mode: fast class stale after 2 s
    }

    @Test func consultHoldsLastValueWhilePolling() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var reducer = VehicleStateReducer()
        reducer.holdsLastValue = true
        // Before the first reading: "--".
        reducer.apply(.state(ConsultIIMetrics.sessionState(.connecting)))
        #expect(reducer.snapshot(now: t0, alerts: []).reading(.standard(.rpm)).value == nil)
        reducer.apply(.state(ConsultIIMetrics.sessionState(.running)))
        #expect(reducer.snapshot(now: t0, alerts: []).reading(.standard(.coolant)).value == nil)
        reducer.apply(.sample(Sample(key: .standard(.rpm), value: 862.5, date: t0)))
        reducer.apply(.sample(Sample(key: .standard(.coolant), value: 86, date: t0)))
        // Late values keep their last good reading (no flicker), as fresh.
        let late = reducer.snapshot(now: t0.addingTimeInterval(60), alerts: [])
        #expect(late.reading(.standard(.rpm)).value == 862.5)
        #expect(late.reading(.standard(.rpm)).status == .fresh)
        #expect(late.reading(.standard(.coolant)).value == 86)
        #expect(late.engine == .running)
        #expect(late.reading(.standard(.load)).value == nil)
        // After stop / disconnect: "--".
        reducer.apply(.state(ConsultIIMetrics.sessionState(.idle)))
        let stopped = reducer.snapshot(now: t0.addingTimeInterval(61), alerts: [])
        #expect(stopped.reading(.standard(.rpm)).value == nil)
        #expect(stopped.reading(.standard(.coolant)).value == nil)
        // Standard mode (default) still blanks stale values.
        var standard = VehicleStateReducer()
        standard.apply(.state(.polling))
        standard.apply(.sample(Sample(key: .standard(.rpm), value: 862.5, date: t0)))
        #expect(standard.snapshot(now: t0.addingTimeInterval(60), alerts: []).reading(.standard(.rpm)).value == nil)
        #expect(standard.snapshot(now: t0.addingTimeInterval(60), alerts: []).reading(.standard(.rpm)).status == .stale)
    }

    @Test func routingGate() {
        var s = AppSettings.defaults
        s.transport = .bluetooth
        s.vehicleProtocol = .nissanConsultII
        #expect(s.usesConsultSession)
        #expect(s.allowsNormalSession(diagnosticsOwnsAdapter: false))
        #expect(!s.allowsNormalSession(diagnosticsOwnsAdapter: true))
        s.vehicleProtocol = .standardOBD2
        #expect(!s.usesConsultSession)
    }

    /// Narrow sideways tiles: about 80 pt for the label.
    @Test(arguments: ConsultIIMetrics.extras + ConsultIIMetrics.derived)
    func compactLabelIsShort(_ x: ConsultIIExtraMetric) {
        #expect(x.compactLabel != x.name)
        #expect(x.compactLabel.count <= 10)
        #expect(x.name.contains("(unconfirmed)") == x.compactLabel.hasSuffix("?"))
    }

    @Test func compactLabelsAreUnique() {
        let all = (ConsultIIMetrics.extras + ConsultIIMetrics.derived).map(\.compactLabel)
        #expect(Set(all).count == all.count)
    }
}

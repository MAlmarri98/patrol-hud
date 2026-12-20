// ConsultIIMetrics.swift. Pure mapping from Consult II rows to dashboard samples (VehicleState reducer input).
// Every Consult id with a numeric conversion maps to a dashboard key; unconfirmed ones carry "(unconfirmed)"
// in their name and are only polled when the user puts them on the layout.
import Foundation
import PIDDecoding

/// A dashboard metric that has no standard MetricID (shown as a `.custom` key with a fixed UUID).
public struct ConsultIIExtraMetric: Sendable, Equatable {
    public let id: UUID
    public let name: String
    public let unit: String
    public let range: ClosedRange<Double>
    public let decimals: Int

    public var key: MetricKey { .custom(id) }
}

/// One entry of the Consult gauge picker list.
public struct ConsultIISelectable: Sendable, Equatable {
    public let consultID: UInt16
    public let key: MetricKey
    public let name: String
    public let unit: String
    public let confidence: ConsultIIConfidence
}

public enum ConsultIIMetrics {
    /// Fixed UUID per Consult id ("C0A50117-0000-4000-8000-00000000" + id hex) so layouts and trips stay stable.
    static func uuid(_ id: UInt16) -> UUID {
        UUID(uuidString: "C0A50117-0000-4000-8000-00000000" + ConsultIIHex.id(id))!
    }

    private static func extra(_ id: UInt16, _ name: String, _ unit: String, _ range: ClosedRange<Double>,
                              _ decimals: Int) -> ConsultIIExtraMetric {
        ConsultIIExtraMetric(id: uuid(id), name: name, unit: unit, range: range, decimals: decimals)
    }

    public static let mafVoltage = extra(0x1204, "MAF voltage", "V", 0...5, 2)
    public static let stft2 = extra(0x1124, "Short fuel trim B2", "%", -25...25, 0)

    /// Extras keyed by Consult id, in picker order.
    public static let extraByID: [(UInt16, ConsultIIExtraMetric)] = [
        (0x1204, mafVoltage),
        (0x1221, extra(0x1221, "Lowest MAF voltage", "V", 0...5, 3)),
        (0x1222, extra(0x1222, "Highest MAF voltage", "V", 0...5, 3)),
        (0x1124, stft2),
        (0x1126, extra(0x1126, "Long fuel trim B2", "%", -25...25, 0)),
        (0x1147, extra(0x1147, "Lowest STFT B1", "%", -50...50, 0)),
        (0x1148, extra(0x1148, "Highest STFT B1", "%", -50...50, 0)),
        (0x1206, extra(0x1206, "Injection pulse #1", "ms", 0...20, 2)),
        (0x1207, extra(0x1207, "Injection pulse #2", "ms", 0...20, 2)),
        (0x1208, extra(0x1208, "Base injection", "ms", 0...20, 2)),
        (0x121B, extra(0x121B, "Base inj. high threshold", "ms", 0...20, 2)),
        (0x121C, extra(0x121C, "Base inj. low threshold", "ms", 0...20, 2)),
        (0x120D, extra(0x120D, "Accel pedal sensor 1", "V", 0...5, 3)),
        (0x120E, extra(0x120E, "Accel pedal sensor 2", "V", 0...5, 3)),
        (0x120F, extra(0x120F, "Throttle sensor 1", "V", 0...5, 3)),
        (0x1210, extra(0x1210, "Throttle sensor 2", "V", 0...5, 3)),
        (0x110D, extra(0x110D, "Idle RPM setpoint", "rpm", 0...2000, 0)),
        (0x1150, extra(0x1150, "O2 heater duty", "%", 0...300, 0)),
        (0x1118, extra(0x1118, "O2 sensor 1 B1 (unconfirmed)", "V", 0...1.2, 2)),
        (0x1119, extra(0x1119, "O2 sensor 1 B2 (unconfirmed)", "V", 0...1.2, 2)),
        (0x1108, extra(0x1108, "Ignition timing raw (unconfirmed)", "", 0...255, 0)),
        (0x1110, extra(0x1110, "Idle corr./EVAP raw (unconfirmed)", "", 0...255, 0)),
    ]

    public static let extras: [ConsultIIExtraMetric] = extraByID.map { $0.1 }

    public static func extra(for id: UUID) -> ConsultIIExtraMetric? {
        extras.first { $0.id == id }
    }

    /// Consult id -> dashboard key (standard metrics first, then extras).
    public static let keyByID: [UInt16: MetricKey] = {
        var map: [UInt16: MetricKey] = [
            0x1201: .standard(.rpm),
            0x1101: .standard(.coolant),
            0x1103: .standard(.voltage),
            0x1102: .standard(.speed),
            0x1123: .standard(.stft1),
            0x1125: .standard(.ltft1),
            0x1209: .standard(.maf),
        ]
        for (id, x) in extraByID { map[id] = x.key }
        return map
    }()

    /// Reverse of `keyByID`.
    public static func consultID(for key: MetricKey) -> UInt16? {
        keyByID.first { $0.value == key }?.key
    }

    /// Main-session core poll lists: fast ids every cycle, slow ids every `ConsultIISession.slowEvery`th cycle.
    public static let fastIDs: [UInt16] = [0x1201, 0x1102, 0x1209, 0x1123, 0x1124, 0x1204]
    public static let slowIDs: [UInt16] = [0x1101, 0x1103]
    public static var dashboardIDs: [UInt16] { fastIDs + slowIDs }

    /// Layout ids that may join the fast list (fast-changing signals).
    public static let fastCapableIDs: Set<UInt16> = [0x1206, 0x1207, 0x1208, 0x120D, 0x120E, 0x120F, 0x1210]
    /// At most this many layout ids are added to the fast list; the rest go to the slow list.
    public static let maxExtraFast = 3

    /// Poll lists for the main session: core ids plus every id the layout uses (bounded: a layout has at most
    /// 2 flanks + 6 strip slots, so at most 8 extra ids, of which `maxExtraFast` can be fast).
    public static func pollPlan(layoutKeys: [MetricKey]) -> (fast: [UInt16], slow: [UInt16]) {
        var fast = fastIDs
        var slow = slowIDs
        var addedFast = 0
        for key in layoutKeys {
            guard let id = consultID(for: key), !fast.contains(id), !slow.contains(id) else { continue }
            if fastCapableIDs.contains(id), addedFast < maxExtraFast {
                fast.append(id)
                addedFast += 1
            } else {
                slow.append(id)
            }
        }
        return (fast, slow)
    }

    /// Standard metrics the Consult main session provides (mode 01 codes, used for the gauge picker).
    public static var supported: SupportedPIDs {
        var s = SupportedPIDs()
        for code: UInt8 in [0x0C, 0x05, 0x42, 0x0D, 0x06, 0x07, 0x10] { s.insert(code) }
        return s
    }

    /// Every value a Consult layout can show, in picker order: standard metrics, then extras.
    /// Unconfirmed values carry "(unconfirmed)" in `name`.
    public static var selectable: [ConsultIISelectable] {
        let standard: [(UInt16, String, String)] = [
            (0x1201, "Engine speed", "rpm"), (0x1102, "Vehicle speed", "km/h"), (0x1101, "Coolant temp", "C"),
            (0x1103, "Battery voltage", "V"), (0x1209, "MAF air flow", "g/s"),
            (0x1123, "Short fuel trim B1", "%"), (0x1125, "Long fuel trim B1", "%"),
        ]
        var out: [ConsultIISelectable] = []
        for (id, name, unit) in standard {
            if let key = keyByID[id] {
                let level = ConsultIICandidates.candidate(for: id).confidence
                out.append(ConsultIISelectable(consultID: id, key: key, name: name, unit: unit, confidence: level))
            }
        }
        for (id, x) in extraByID {
            let level = ConsultIICandidates.candidate(for: id).confidence
            out.append(ConsultIISelectable(consultID: id, key: x.key, name: x.name, unit: x.unit, confidence: level))
        }
        return out
    }

    /// Every key the Consult main session can fill (standard + extras).
    public static var providedKeys: [MetricKey] {
        selectable.map(\.key)
    }

    /// The dashboard key for `id`, or nil when the id has no numeric mapping.
    public static func key(for id: UInt16) -> MetricKey? {
        keyByID[id]
    }

    /// New samples since the last call. A row yields a sample only when its status is "ok", it has a value,
    /// its id is mapped, and its `lastUpdate` differs from `lastSeen[id]` (which is updated).
    public static func samples(from rows: [ConsultIIRow], lastSeen: inout [UInt16: Date]) -> [Sample] {
        var out: [Sample] = []
        for row in rows {
            guard row.status == "ok", let value = row.candidateValue, let date = row.lastUpdate,
                  let key = key(for: row.id) else { continue }
            if lastSeen[row.id] == date { continue }
            lastSeen[row.id] = date
            out.append(Sample(key: key, value: value, date: date))
        }
        return out
    }

    /// Session state for the reducer / status UI. `failed` maps to idle (the reason is logged by the caller).
    public static func sessionState(_ state: ConsultIIState) -> SessionState {
        switch state {
        case .idle, .failed: .idle
        case .connecting: .connecting
        case .running: .polling
        }
    }

    public static let protocolDescription = "Nissan Consult II (KWP2000, ISO 14230)"
}

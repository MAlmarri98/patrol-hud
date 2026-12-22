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
    /// Short label for the narrow sideways gauges, 10 characters at most. "?" = unconfirmed.
    public var compactLabel: String { ConsultIIMetrics.compactLabels[id] ?? name }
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

    /// Derived dashboard values (no Consult id of their own; the app computes them from MAF 0x1209 and speed
    /// 0x1102). Ids 0xF0xx never collide with real Consult ids. Offered in the picker after the extras.
    public static let horsepower = extra(0xF001, "HP (est.)", "hp", 0...300, 0)
    public static let fuelEconomy = extra(0xF002, "Fuel economy (approx.)", "L/100 km", 0...40, 1)
    public static let instFuel = extra(0xF003, "Inst. fuel cons. (approx.)", "L/100 km", 0...30, 1)
    public static let fuelUsed = extra(0xF004, "Fuel used (approx.)", "L", 0...100, 2)
    public static let fuelRange = extra(0xF005, "Fuel range (approx.)", "km", 0...800, 0)
    public static let derived: [ConsultIIExtraMetric] = [horsepower, fuelEconomy, instFuel, fuelUsed, fuelRange]
    /// Derived keys that need the fuel model (injection pulse, airflow, speed, RPM).
    static let fuelKeys: Set<MetricKey> = [fuelEconomy.key, instFuel.key, fuelUsed.key, fuelRange.key]

    static let compactLabels: [UUID: String] = {
        let byID: [UInt16: String] = [
            0x1204: "MAF volts", 0x1221: "MAF low", 0x1222: "MAF high", 0x1124: "STFT B2", 0x1126: "LTFT B2",
            0x1147: "STFT low", 0x1148: "STFT high", 0x1206: "Inj. #1", 0x1207: "Inj. #2", 0x1208: "Base inj.",
            0x121B: "Base high", 0x121C: "Base low", 0x120D: "Pedal 1", 0x120E: "Pedal 2", 0x120F: "TPS 1",
            0x1210: "TPS 2", 0x110D: "Idle set", 0x1150: "O2 heater", 0x1118: "O2 B1?", 0x1119: "O2 B2?",
            0x1108: "Ign. raw?", 0x1110: "Idle raw?",
            0xF001: "HP est.", 0xF002: "Economy", 0xF003: "Inst. fuel", 0xF004: "Fuel used", 0xF005: "Range",
        ]
        return Dictionary(uniqueKeysWithValues: byID.map { (uuid($0.key), $0.value) })
    }()

    /// Consult ids a derived key needs polled while it is on the layout.
    public static func dependencies(of key: MetricKey) -> [UInt16] {
        if key == horsepower.key { return [0x1209] }
        if fuelKeys.contains(key) { return [0x1209, 0x1206, 0x1102, 0x1201] }
        return []
    }

    public static func extra(for id: UUID) -> ConsultIIExtraMetric? {
        extras.first { $0.id == id } ?? derived.first { $0.id == id }
    }

    /// True for any key built from a Consult id UUID, including ids no longer offered (e.g. the removed
    /// "Injection B1" 0x1209 extra that older layouts may still hold).
    public static func isConsultKey(_ key: MetricKey) -> Bool {
        guard case .custom(let id) = key else { return false }
        return id.uuidString.uppercased().hasPrefix("C0A50117-0000-4000-8000-00000000")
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

    /// The fixed top gauge (RPM + speed): polled every cycle by the main session.
    public static let fastIDs: [UInt16] = [0x1201, 0x1102]
    /// Ids the alert rules need when present (coolant, battery).
    public static let alertIDs: [UInt16] = [0x1101, 0x1103]

    /// Poll lists for the main session: only what is shown or needed. `fast` = RPM + speed (every cycle);
    /// `slow` = the layout ids in order (deduped), then the ids of `alertKeys` (alert rule metrics), polled
    /// round-robin one per cycle. Unmapped keys are skipped.
    public static func pollPlan(layoutKeys: [MetricKey], alertKeys: [MetricKey] = []) -> (fast: [UInt16], slow: [UInt16]) {
        // Injection pulse (1206) joins the fast list only while a fuel tile/card/graph is on the layout.
        var fast = fastIDs
        if layoutKeys.contains(where: { fuelKeys.contains($0) }) {
            fast.append(0x1206)
        }
        var slow: [UInt16] = []
        for key in layoutKeys + alertKeys {
            let ids = consultID(for: key).map { [$0] } ?? dependencies(of: key)
            for id in ids where !fast.contains(id) && !slow.contains(id) { slow.append(id) }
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
        selectable.map(\.key) + derived.map(\.key)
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

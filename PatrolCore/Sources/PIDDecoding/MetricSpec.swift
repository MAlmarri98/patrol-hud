// MetricSpec.swift (WP1). Standard mode 01 metrics: metadata and decode formulas (PLAN 3.1 table).
import Foundation

public struct MetricSpec: Sendable {
    public let id: MetricID
    public let pid: PID
    public let name: String
    public let unit: String
    public let dataBytes: Int
    public let range: ClosedRange<Double>
    public let decimals: Int
    public let pollClass: PollClass

    public init(id: MetricID, pid: PID, name: String, unit: String, dataBytes: Int,
                range: ClosedRange<Double>, decimals: Int, pollClass: PollClass) {
        self.id = id
        self.pid = pid
        self.name = name
        self.unit = unit
        self.dataBytes = dataBytes
        self.range = range
        self.decimals = decimals
        self.pollClass = pollClass
    }

    /// Decodes the data bytes that follow the `41 xx` echo (extra trailing bytes are ignored).
    /// Returns nil if there are too few bytes or the result is outside `range`.
    public func decode(_ data: [UInt8]) -> Double? {
        guard dataBytes > 0, data.count >= dataBytes else { return nil }
        let a = Double(data[0])
        let b = data.count > 1 ? Double(data[1]) : 0
        let value: Double
        switch id {
        case .rpm: value = (256 * a + b) / 4
        case .speed: value = a
        case .throttle, .load: value = a * 100 / 255
        case .coolant, .intakeTemp: value = a - 40
        case .voltage: value = (256 * a + b) / 1000
        case .maf: value = (256 * a + b) / 100
        case .timing: value = a / 2 - 64
        case .stft1, .ltft1: value = (a - 128) * 100 / 128
        case .oilTemp: value = a - 40
        case .boost, .baro: value = a   // raw kPa (boost is converted to bar by the reducer)
        }
        guard value.isFinite, range.contains(value) else { return nil }
        return value
    }
}

public enum StandardPIDs {
    /// Ranges are the full physical range of each SAE J1979 formula (min byte .. max byte).
    public static let all: [MetricSpec] = [
        MetricSpec(id: .rpm, pid: PID(mode: 0x01, code: 0x0C), name: "Engine RPM", unit: "rpm",
                   dataBytes: 2, range: 0...16383.75, decimals: 0, pollClass: .fast),
        MetricSpec(id: .speed, pid: PID(mode: 0x01, code: 0x0D), name: "Speed", unit: "km/h",
                   dataBytes: 1, range: 0...255, decimals: 0, pollClass: .medium),
        MetricSpec(id: .throttle, pid: PID(mode: 0x01, code: 0x11), name: "Throttle", unit: "%",
                   dataBytes: 1, range: 0...100, decimals: 0, pollClass: .medium),
        MetricSpec(id: .load, pid: PID(mode: 0x01, code: 0x04), name: "Engine Load", unit: "%",
                   dataBytes: 1, range: 0...100, decimals: 0, pollClass: .medium),
        MetricSpec(id: .coolant, pid: PID(mode: 0x01, code: 0x05), name: "Coolant", unit: "°C",
                   dataBytes: 1, range: -40...215, decimals: 0, pollClass: .slow),
        MetricSpec(id: .voltage, pid: PID(mode: 0x01, code: 0x42), name: "Voltage", unit: "V",
                   dataBytes: 2, range: 0...65.535, decimals: 1, pollClass: .slow),
        MetricSpec(id: .intakeTemp, pid: PID(mode: 0x01, code: 0x0F), name: "Intake Air", unit: "°C",
                   dataBytes: 1, range: -40...215, decimals: 0, pollClass: .verySlow),
        MetricSpec(id: .maf, pid: PID(mode: 0x01, code: 0x10), name: "MAF", unit: "g/s",
                   dataBytes: 2, range: 0...655.35, decimals: 1, pollClass: .slow),
        MetricSpec(id: .timing, pid: PID(mode: 0x01, code: 0x0E), name: "Timing Advance", unit: "°",
                   dataBytes: 1, range: -64...63.5, decimals: 1, pollClass: .slow),
        MetricSpec(id: .stft1, pid: PID(mode: 0x01, code: 0x06), name: "STFT B1", unit: "%",
                   dataBytes: 1, range: -100...99.21875, decimals: 1, pollClass: .verySlow),
        MetricSpec(id: .ltft1, pid: PID(mode: 0x01, code: 0x07), name: "LTFT B1", unit: "%",
                   dataBytes: 1, range: -100...99.21875, decimals: 1, pollClass: .verySlow),
        MetricSpec(id: .oilTemp, pid: PID(mode: 0x01, code: 0x5C), name: "Oil Temp", unit: "°C",
                   dataBytes: 1, range: -40...215, decimals: 0, pollClass: .slow),
        // Boost: PID 010B returns MAP in kPa (raw). `range` is the raw kPa range; the reducer converts to bar.
        MetricSpec(id: .boost, pid: PID(mode: 0x01, code: 0x0B), name: "Boost", unit: "bar",
                   dataBytes: 1, range: 0...255, decimals: 2, pollClass: .medium),
        MetricSpec(id: .baro, pid: PID(mode: 0x01, code: 0x33), name: "Barometric", unit: "kPa",
                   dataBytes: 1, range: 0...255, decimals: 0, pollClass: .verySlow),
    ]

    /// Every `MetricID` has exactly one entry in `all`.
    public static func spec(_ id: MetricID) -> MetricSpec {
        guard let s = all.first(where: { $0.id == id }) else {
            preconditionFailure("StandardPIDs.all is missing \(id)")
        }
        return s
    }

    /// The standard metric for a mode 01 PID code, if any.
    public static func spec(forCode code: UInt8) -> MetricSpec? {
        all.first { $0.pid.mode == 0x01 && $0.pid.code == code }
    }
}

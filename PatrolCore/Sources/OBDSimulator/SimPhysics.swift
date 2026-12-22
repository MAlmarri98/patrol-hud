// SimPhysics.swift (WP4). Time-based physical models for the simulator scenarios, plus PID value encoding.
// Everything here is a pure function of (scenario, seconds since the scenario started): no randomness,
// so tests are deterministic.
import Foundation
import PIDDecoding

public enum SimTiming {
    /// In the `.disconnection` scenario the link is dropped this long after each successful `open()`.
    public static let dropInterval: Duration = .seconds(20)
    /// In the `.disconnection` scenario `open()` throws this many times before it succeeds (after every drop too).
    public static let openFailuresBeforeSuccess = 2
}

/// The physical state of the imaginary car at one instant.
struct SimPhysical: Sendable, Equatable {
    var rpm: Double
    var speed: Double      // km/h
    var coolant: Double    // deg C
    var volts: Double
    var load: Double       // %
    var throttle: Double   // %
    var iat: Double        // deg C
    var maf: Double        // g/s
    var timing: Double     // deg
    var stft: Double       // %
    var ltft: Double       // %
    var oil: Double = 95       // deg C
    var baro: Double = 101     // kPa

    /// Intake manifold pressure (kPa). The engine has no turbo, so "boost" is vacuum that fades with load.
    var map: Double { min(baro - 2, 22 + load * 0.9) }
}

enum SimModel {
    /// `t` = seconds since the scenario started (negative values are treated as 0).
    static func state(_ scenario: Scenario, t rawT: Double) -> SimPhysical {
        let t = max(0, rawT)
        var p = SimPhysical(
            rpm: 750, speed: 0, coolant: 90, volts: 14.0, load: 25, throttle: 14, iat: 30,
            maf: 3.0, timing: 10, stft: 1.2 * sin(t * 0.7), ltft: 2.3)
        switch scenario {
        case .idle, .disconnection:
            p.rpm = 750 + 25 * sin(t * 1.7)
            p.oil = 92
        case .coldStart:
            p.rpm = 800 + 500 * exp(-t / 60)
            p.coolant = min(90, 15 + t * 0.4)
            p.oil = min(92, 15 + t * 0.25)
            p.iat = 15 + min(t * 0.05, 10)
            p.volts = 14.1
            p.load = 35
            p.maf = 4.0
        case .driving:
            let phase: Double = 2.0 * Double.pi * t / 60.0
            let cyc: Double = 0.5 - 0.5 * cos(phase)   // 0 ... 1 ... 0 every 60 s
            p.speed = 110 * cyc
            let wobble: Double = 40.0 * sin(t * 3.0)
            p.rpm = 800.0 + 28.0 * p.speed + wobble
            p.throttle = 10 + 35 * cyc
            p.load = 20 + 50 * cyc
            p.maf = 2 + 35 * cyc
            p.oil = 96 + 5 * cyc
            p.timing = 12 + 18 * cyc
            p.volts = 14.1
        case .overheating:
            p.rpm = 1800 + 30 * sin(t * 2)
            p.speed = 50
            p.coolant = min(125, 95 + t * 0.25)   // passes 112 at t = 68 s
            p.oil = min(135, 100 + t * 0.25)
            p.volts = 13.9
            p.load = 45
            p.throttle = 22
            p.maf = 12
        case .lowVoltage:
            p.rpm = 800 + 20 * sin(t * 1.3)
            p.volts = 12.4
        }
        return p
    }

    // MARK: PID encoding (inverse of the standard formulas)

    /// PIDs above 0x40 are only reachable when the simulator advertises the 0140 bitmap.
    static let supportedPIDs: Set<UInt8> = [
        0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x33, 0x5C,
    ]

    static func byte(_ d: Double) -> UInt8 { UInt8(max(0, min(255, d.rounded()))) }

    static func word(_ d: Double) -> [UInt8] {
        let v = UInt16(max(0, min(65535, d.rounded())))
        return [UInt8(v >> 8), UInt8(v & 0xFF)]
    }

    /// Data bytes (after the `41 xx` echo) for a mode 01 PID, or nil if the PID is not simulated.
    static func data(pid: UInt8, _ p: SimPhysical) -> [UInt8]? {
        switch pid {
        case 0x04: [byte(p.load * 255 / 100)]
        case 0x05: [byte(p.coolant + 40)]
        case 0x06: [byte(p.stft * 128 / 100 + 128)]
        case 0x07: [byte(p.ltft * 128 / 100 + 128)]
        case 0x0B: [byte(p.map)]
        case 0x0C: word(p.rpm * 4)
        case 0x0D: [byte(p.speed)]
        case 0x0E: [byte((p.timing + 64) * 2)]
        case 0x0F: [byte(p.iat + 40)]
        case 0x10: word(p.maf * 100)
        case 0x11: [byte(p.throttle * 255 / 100)]
        case 0x33: [byte(p.baro)]
        case 0x42: word(p.volts * 1000)
        case 0x5C: [byte(p.oil + 40)]
        default: nil
        }
    }
}

enum SimDTCCodec {
    /// "P0128" -> (0x01, 0x28). Returns nil for malformed text.
    static func encode(_ code: String) -> (UInt8, UInt8)? {
        let c = Array(code.uppercased())
        guard c.count == 5 else { return nil }
        let letter: Int
        switch c[0] {
        case "P": letter = 0
        case "C": letter = 1
        case "B": letter = 2
        case "U": letter = 3
        default: return nil
        }
        guard let d2 = c[1].hexDigitValue, d2 <= 3,
              let n3 = c[2].hexDigitValue, let n4 = c[3].hexDigitValue, let n5 = c[4].hexDigitValue
        else { return nil }
        return (UInt8(letter << 6 | d2 << 4 | n3), UInt8(n4 << 4 | n5))
    }
}

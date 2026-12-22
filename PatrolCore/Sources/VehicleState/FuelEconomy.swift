// FuelEconomy.swift. Pure estimates derived from the Consult MAF reading (0x1209, g/s) and vehicle speed (0x1102):
//   - Estimated horsepower (rule of thumb, not a dyno number).
//   - Approximate fuel use (L/h, L/100 km) with a trip average and a rolling history for the graph.
//
// Fuel model. Primary: injector pulse width (Consult 0x1206, ms). TB48DE: 6 cylinders, sequential, one injection per
// cylinder per 2 revs, so injector-ms per minute = PW x RPM/2 x 6. One learned constant k (liters per injector-ms)
// converts it to fuel; nothing about injector flow or dead time is hardcoded.
//   - Learning: the user enters one fill-up (default 125 L over 620 km = 20.16 L/100 km). After `minCalibrationKm`
//     driven with the injector method, k = target * km/100 / total injector-ms, so the long-run average equals it.
//   - Seed (before that distance): k = MAF-method liters / injector-ms over the same samples, so early numbers
//     match the airflow method (L/h = MAF g/s x 3600 / (14.7 x 745)).
//   - Fuel cut (PW ~ 0, or near zero above idle while coasting) is 0 L/h.
//   - No 0x1206: MAF x (1 + (STFT+LTFT)/100) x a learned MAF scale (same fill-up fit).
// Range and tank level live in FuelTank.swift.
import Foundation
import PIDDecoding

public enum HorsepowerEstimator {
    /// Standard petrol rule of thumb: about 1.25 hp per g/s of intake air.
    public static let hpPerGramPerSecond: Double = 1.25

    /// Estimated hp from MAF g/s, clamped to >= 0. Nil when `maf` is not finite.
    public static func hp(mafGramsPerSecond maf: Double) -> Double? {
        guard maf.isFinite else { return nil }
        return max(0, maf * hpPerGramPerSecond)
    }

    public static let label = "HP (est.)"
}

/// Raw totals accumulated across launches (persisted in `AppSettings`).
public struct FuelTotals: Sendable, Equatable, Codable {
    /// MAF method (trim-corrected) liters and the km driven while it was measured.
    public var rawLiters: Double
    public var km: Double
    /// Injector method: total injector-ms (fuel cut counted as 0) and km driven while it was measured.
    public var injectorMs: Double
    public var injectorKm: Double
    /// MAF-method liters and injector-ms over the same non-cut samples (the seed for k).
    public var seedLiters: Double
    public var seedMs: Double

    public init(rawLiters: Double = 0, km: Double = 0, injectorMs: Double = 0, injectorKm: Double = 0,
                seedLiters: Double = 0, seedMs: Double = 0) {
        self.rawLiters = rawLiters; self.km = km
        self.injectorMs = injectorMs; self.injectorKm = injectorKm
        self.seedLiters = seedLiters; self.seedMs = seedMs
    }

    enum CodingKeys: String, CodingKey { case rawLiters, km, injectorMs, injectorKm, seedLiters, seedMs }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rawLiters = try c.decodeIfPresent(Double.self, forKey: .rawLiters) ?? 0
        km = try c.decodeIfPresent(Double.self, forKey: .km) ?? 0
        injectorMs = try c.decodeIfPresent(Double.self, forKey: .injectorMs) ?? 0
        injectorKm = try c.decodeIfPresent(Double.self, forKey: .injectorKm) ?? 0
        seedLiters = try c.decodeIfPresent(Double.self, forKey: .seedLiters) ?? 0
        seedMs = try c.decodeIfPresent(Double.self, forKey: .seedMs) ?? 0
    }
}

public enum FuelMethod: String, Sendable, Equatable {
    case injector, maf
}

public enum FuelEconomy {
    /// Stoichiometric air/fuel ratio for petrol.
    public static let airFuelRatio: Double = 14.7
    /// Petrol density in grams per liter.
    public static let fuelDensityGramsPerLiter: Double = 745
    /// Accumulated distance needed before the learned values replace the seed.
    public static let minCalibrationKm: Double = 20
    /// Below this speed the card shows L/h instead of L/100 km.
    public static let movingSpeedKmh: Double = 5
    public static let defaultCalibrationLiters: Double = 125
    public static let defaultCalibrationKm: Double = 620
    /// TB48DE: 6 cylinders, one injection per cylinder per 2 revolutions.
    public static let cylinders: Double = 6
    /// Pulse width (ms) below which the injectors are treated as cut.
    public static let cutPulseMs: Double = 0.3
    /// Near-zero pulse width that counts as fuel cut when RPM is above idle and the car is moving.
    public static let coastPulseMs: Double = 0.8
    public static let idleRPM: Double = 1100

    /// Raw fuel rate in L/h = MAF g/s * 3600 / (14.7 * 745).
    public static func rawLitersPerHour(mafGramsPerSecond maf: Double) -> Double? {
        guard maf.isFinite else { return nil }
        return max(0, maf) * 3600 / (airFuelRatio * fuelDensityGramsPerLiter)
    }

    /// Injector-ms per minute = PW x RPM / 2 x cylinders.
    public static func injectorMsPerMinute(pulseMs: Double, rpm: Double) -> Double {
        max(0, pulseMs) * max(0, rpm) / 2 * cylinders
    }

    public static func isFuelCut(pulseMs: Double, rpm: Double, speedKmh: Double?) -> Bool {
        if pulseMs < cutPulseMs { return true }
        return pulseMs < coastPulseMs && rpm > idleRPM && (speedKmh ?? 0) > movingSpeedKmh
    }

    /// L/h from injector-ms per minute and k (liters per injector-ms).
    public static func litersPerHour(k: Double, injectorMsPerMinute ms: Double) -> Double { k * ms * 60 }

    /// Target consumption in L/100 km from a fill-up (nil when either value is not positive).
    public static func targetLitersPer100(liters: Double, km: Double) -> Double? {
        guard liters.isFinite, km.isFinite, liters > 0, km > 0 else { return nil }
        return liters / km * 100
    }

    /// MAF scale: 1.0 until `minCalibrationKm` is accumulated or without a target.
    public static func calibrationFactor(totals: FuelTotals, targetLitersPer100: Double?) -> Double {
        guard let target = targetLitersPer100, totals.km >= minCalibrationKm, totals.rawLiters > 0 else { return 1 }
        let rawAvg = totals.rawLiters / totals.km * 100
        return min(5, max(0.2, target / rawAvg))
    }

    /// Learned k (L per injector-ms): nil until `minCalibrationKm` was driven with the injector method.
    public static func learnedK(totals: FuelTotals, targetLitersPer100: Double?) -> Double? {
        guard let target = targetLitersPer100, totals.injectorKm >= minCalibrationKm, totals.injectorMs > 0 else { return nil }
        return target * totals.injectorKm / 100 / totals.injectorMs
    }

    /// Seed k: MAF-method liters per injector-ms over the same samples.
    public static func seedK(totals: FuelTotals) -> Double? {
        guard totals.seedMs > 0, totals.seedLiters > 0 else { return nil }
        return totals.seedLiters / totals.seedMs
    }

    /// k in use: learned when available, else the seed.
    public static func k(totals: FuelTotals, targetLitersPer100: Double?) -> Double? {
        learnedK(totals: totals, targetLitersPer100: targetLitersPer100) ?? seedK(totals: totals)
    }

    public enum Display: Sendable, Equatable {
        case litersPer100(Double)
        case litersPerHour(Double)
    }

    /// L/100 km when moving faster than 5 km/h, otherwise L/h. `litersPerHour` is already calibrated.
    public static func display(litersPerHour: Double, speedKmh: Double?) -> Display {
        if let v = speedKmh, v > movingSpeedKmh { return .litersPer100(litersPerHour / v * 100) }
        return .litersPerHour(litersPerHour)
    }
}

/// Live state for the fuel card, the fuel tiles and the HP tile. Call `advance` on the app's periodic tick.
public struct FuelTracker: Sendable, Equatable {
    public struct Point: Sendable, Equatable, Identifiable {
        public let date: Date
        public let litersPer100: Double
        public var id: Date { date }
    }

    public struct Step: Sendable, Equatable {
        public var liters: Double?
        public var km: Double = 0
    }

    /// Rolling graph window.
    public static let window: TimeInterval = 12 * 60
    /// Smoothing weight per advance (0.5 s ticks, about 1 s time constant).
    static let alpha = 0.4
    static let hpAlpha = 0.3
    static let maxStep: TimeInterval = 2
    static let pointInterval: TimeInterval = 2
    /// Trip average needs at least this distance to be meaningful.
    static let minTripKm = 0.3

    /// Persisted totals (the app stores these in `AppSettings`).
    public var totals: FuelTotals
    public private(set) var hp: Double?
    /// Smoothed calibrated rate in L/h.
    public private(set) var smoothedLitersPerHour: Double?
    public private(set) var method: FuelMethod?
    public private(set) var speedKmh: Double?
    public private(set) var history: [Point] = []
    /// Calibrated liters used since this tracker was created (a new session starts a new tracker).
    public private(set) var usedLiters: Double = 0
    /// What the last `advance` added: calibrated liters (nil without a fuel reading) and km (whenever speed is known).
    public private(set) var lastStep = Step()
    public private(set) var tripLiters: Double = 0
    public private(set) var tripKm: Double = 0
    private var lastDate: Date?
    private var lastPointDate: Date?
    private var lastSpeedDate: Date?

    public init(totals: FuelTotals = FuelTotals()) {
        self.totals = totals
    }

    /// Feeds one set of fresh readings. `maf` g/s, `speed` km/h, `rpm`, `pulseMs` (Consult 0x1206), trims in %.
    /// Any may be nil. Totals are accumulated only when the pieces needed for each ratio are present.
    public mutating func advance(maf: Double?, speed: Double?, rpm: Double? = nil, pulseMs: Double? = nil,
                                 stft: Double? = nil, ltft: Double? = nil, now: Date, target: Double?) {
        speedKmh = speed
        lastStep = Step()
        if let speed, speed.isFinite {
            if let last = lastSpeedDate {
                let dt = now.timeIntervalSince(last)
                if dt > 0, dt <= Self.maxStep { lastStep.km = max(0, speed) * dt / 3600 }
            }
            lastSpeedDate = now
        } else {
            lastSpeedDate = nil
        }
        let maf = maf.flatMap { $0.isFinite ? $0 : nil }
        if let maf, let rawHP = HorsepowerEstimator.hp(mafGramsPerSecond: maf) {
            hp = max(0, hp.map { $0 + Self.hpAlpha * (rawHP - $0) } ?? rawHP)
        } else {
            hp = nil
        }
        let trim = min(50, max(-50, (stft.flatMap { $0.isFinite ? $0 : nil } ?? 0) + (ltft.flatMap { $0.isFinite ? $0 : nil } ?? 0)))
        let mafLph = maf.flatMap { FuelEconomy.rawLitersPerHour(mafGramsPerSecond: $0) }.map { $0 * (1 + trim / 100) }
        var msPerMin: Double?
        var cut = false
        if let pulseMs, let rpm, pulseMs.isFinite, rpm.isFinite {
            cut = FuelEconomy.isFuelCut(pulseMs: pulseMs, rpm: rpm, speedKmh: speed)
            msPerMin = cut ? 0 : FuelEconomy.injectorMsPerMinute(pulseMs: pulseMs, rpm: rpm)
        }
        guard mafLph != nil || msPerMin != nil else {
            smoothedLitersPerHour = nil; method = nil; lastDate = nil
            return
        }

        let dt = lastDate.map { now.timeIntervalSince($0) }
        lastDate = now
        let step: Double? = dt.flatMap { $0 > 0 && $0 <= Self.maxStep ? $0 : nil }
        if let dt = step {
            let sp = speed.flatMap { $0.isFinite ? max(0, $0) : nil }
            if let mafLph, let sp {
                totals.rawLiters += mafLph * dt / 3600
                totals.km += sp * dt / 3600
            }
            if let ms = msPerMin, let sp {
                totals.injectorMs += ms * dt / 60
                totals.injectorKm += sp * dt / 3600
            }
            if let ms = msPerMin, !cut, let mafLph {
                totals.seedLiters += mafLph * dt / 3600
                totals.seedMs += ms * dt / 60
            }
        }

        // Instant calibrated rate.
        let lph: Double
        if let ms = msPerMin, let k = FuelEconomy.k(totals: totals, targetLitersPer100: target) {
            lph = FuelEconomy.litersPerHour(k: k, injectorMsPerMinute: ms)
            method = .injector
        } else if let mafLph {
            lph = mafLph * FuelEconomy.calibrationFactor(totals: totals, targetLitersPer100: target)
            method = .maf
        } else {
            smoothedLitersPerHour = nil; method = nil
            return
        }
        smoothedLitersPerHour = smoothedLitersPerHour.map { $0 + Self.alpha * (lph - $0) } ?? lph

        guard let dt = step else { return }
        usedLiters += lph * dt / 3600
        lastStep.liters = lph * dt / 3600
        guard let speed, speed.isFinite, let rate = smoothedLitersPerHour else { return }
        tripLiters += lph * dt / 3600
        tripKm += max(0, speed) * dt / 3600
        if speed > FuelEconomy.movingSpeedKmh, lastPointDate.map({ now.timeIntervalSince($0) >= Self.pointInterval }) ?? true {
            lastPointDate = now
            history.append(Point(date: now, litersPer100: rate / speed * 100))
        }
        let cutoff = now.addingTimeInterval(-Self.window)
        if let first = history.first, first.date < cutoff { history.removeAll { $0.date < cutoff } }
    }

    /// What the card shows right now (L/100 km while moving, else L/h).
    public func display() -> FuelEconomy.Display? {
        smoothedLitersPerHour.map { FuelEconomy.display(litersPerHour: $0, speedKmh: speedKmh) }
    }

    /// Smoothed instant L/100 km, only while moving.
    public var instantLitersPer100: Double? {
        guard case .litersPer100(let v)? = display() else { return nil }
        return v
    }

    /// Trip average in L/100 km, nil before `minTripKm`.
    public var tripAverage: Double? { tripKm >= Self.minTripKm ? tripLiters / tripKm * 100 : nil }

    /// k in use (liters per injector-ms), nil until a seed exists.
    public func currentK(target: Double?) -> Double? { FuelEconomy.k(totals: totals, targetLitersPer100: target) }

    /// Calibrated vs raw factor of the method in use (injector: learned k / seed k; MAF: MAF scale).
    public func calibrationVsRaw(target: Double?) -> Double {
        if method == .injector, let l = FuelEconomy.learnedK(totals: totals, targetLitersPer100: target),
           let s = FuelEconomy.seedK(totals: totals) { return l / s }
        if method == .maf { return FuelEconomy.calibrationFactor(totals: totals, targetLitersPer100: target) }
        return 1
    }

    /// Starts a new trip average and an empty graph (totals and fuel used are kept).
    public mutating func resetTrip() {
        tripLiters = 0
        tripKm = 0
        history = []
        lastDate = nil
        lastPointDate = nil
    }

    /// "Reset learning": clears the accumulated totals.
    public mutating func resetLearning() {
        totals = FuelTotals()
    }
}

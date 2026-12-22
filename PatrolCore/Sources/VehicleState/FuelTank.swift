// FuelTank.swift. Approximate tank level and range, counted from the last refuel the user entered.
//   - Remaining liters = liters after that refuel minus the calibrated fuel used since (never below 0).
//   - Range = remaining / long-run L/100 km x 100. The ECU fuel level is never read.
//   - Every full refuel after the first one yields a fill-up sample (liters added and km since the previous full)
//     that feeds the calibration target in `AppSettings`.
import Foundation

public struct RefuelRecord: Sendable, Codable, Equatable, Identifiable {
    public var id: UUID
    public var date: Date
    public var liters: Double
    public var isFull: Bool
    public var odometerKm: Double?
    /// App km counter (`FuelTank.km`) at that moment.
    public var appKm: Double

    public init(id: UUID = UUID(), date: Date, liters: Double, isFull: Bool, odometerKm: Double? = nil, appKm: Double) {
        self.id = id
        self.date = date
        self.liters = liters
        self.isFull = isFull
        self.odometerKm = odometerKm
        self.appKm = appKm
    }
}

public struct FillUpSample: Sendable, Codable, Equatable, Identifiable {
    public var id: UUID
    public var date: Date
    public var liters: Double
    public var km: Double

    public var litersPer100: Double { liters / km * 100 }

    public init(id: UUID = UUID(), date: Date, liters: Double, km: Double) {
        self.id = id
        self.date = date
        self.liters = liters
        self.km = km
    }

    /// Averages outside this are entry mistakes or mostly unrecorded driving; they never reach the calibration.
    public static let plausibleLitersPer100: ClosedRange<Double> = 5...50

    public var isPlausible: Bool {
        liters.isFinite && km.isFinite && liters > 0 && km > 0 && Self.plausibleLitersPer100.contains(litersPer100)
    }
}

public struct FuelTank: Sendable, Codable, Equatable {
    public static let defaultCapacityLiters: Double = 125

    /// Km driven while the app was connected. Only grows; not affected by "Reset learning".
    public private(set) var km: Double = 0
    /// Liters in the tank right after the last refuel, nil until the first refuel is entered.
    public private(set) var litersAtRefuel: Double?
    public private(set) var usedSinceRefuel: Double = 0
    public private(set) var lastRefuel: RefuelRecord?
    /// Reference for the next fill-up sample.
    public private(set) var lastFull: RefuelRecord?
    /// Liters of partial refuels since `lastFull`.
    public private(set) var partialLitersSinceFull: Double = 0

    public init() {}

    /// Nil until the first refuel: the level is unknown and never guessed.
    public var remainingLiters: Double? { litersAtRefuel.map { max(0, $0 - usedSinceRefuel) } }

    public var kmSinceRefuel: Double? { lastRefuel.map { max(0, km - $0.appKm) } }

    public func rangeKm(litersPer100: Double?) -> Double? {
        guard let left = remainingLiters, let avg = litersPer100, avg.isFinite, avg > 0 else { return nil }
        return left / avg * 100
    }

    /// Adds calibrated fuel and distance from one tracker step.
    public mutating func advance(liters: Double, km step: Double) {
        if liters.isFinite, liters > 0 { usedSinceRefuel += liters }
        if step.isFinite, step > 0 { km += step }
    }

    /// Records a refuel. Full: the tank is at `capacity`. Partial: remaining + liters, at most `capacity`
    /// (with no earlier refuel only the added liters are known). Returns a fill-up sample for a full refuel that
    /// follows another full one, or nil when there is no plausible one. Ignored when `liters` is not positive.
    @discardableResult
    public mutating func refuel(liters: Double, full: Bool, odometerKm: Double? = nil, capacity: Double,
                                date: Date) -> FillUpSample? {
        guard liters.isFinite, liters > 0 else { return nil }
        let odometer = odometerKm.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let record = RefuelRecord(date: date, liters: liters, isFull: full, odometerKm: odometer, appKm: km)
        litersAtRefuel = full ? capacity : min(capacity, (remainingLiters ?? 0) + liters)
        usedSinceRefuel = 0
        lastRefuel = record
        guard full else {
            partialLitersSinceFull += liters
            return nil
        }
        let previous = lastFull
        let added = liters + partialLitersSinceFull
        lastFull = record
        partialLitersSinceFull = 0
        guard let previous else { return nil }
        let driven: Double
        if let now = odometer, let before = previous.odometerKm {
            driven = now - before
        } else {
            driven = km - previous.appKm
        }
        let sample = FillUpSample(date: date, liters: added, km: driven)
        return sample.isPlausible ? sample : nil
    }
}

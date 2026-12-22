// Trips.swift (WP3). Trip model and automatic recorder.
import Foundation
import PIDDecoding
import ELM327

public struct TripRow: Sendable, Codable, Equatable {
    public var date: Date
    /// Absent key = no data.
    public var values: [MetricKey: Double]

    public init(date: Date, values: [MetricKey: Double]) {
        self.date = date
        self.values = values
    }
}

public struct TripSummary: Sendable, Codable, Equatable {
    public var duration: Duration
    public var distanceKm: Double?
    public var maxRPM: Double?
    public var maxCoolant: Double?
    public var minVoltage: Double?
    /// Approximate fuel used and average from the calibrated fuel model. Nil on older trips or without fuel data.
    public var fuelLiters: Double?
    public var avgLitersPer100: Double?

    public init(duration: Duration = .zero, distanceKm: Double? = nil, maxRPM: Double? = nil,
                maxCoolant: Double? = nil, minVoltage: Double? = nil,
                fuelLiters: Double? = nil, avgLitersPer100: Double? = nil) {
        self.duration = duration
        self.distanceKm = distanceKm
        self.maxRPM = maxRPM
        self.maxCoolant = maxCoolant
        self.minVoltage = minVoltage
        self.fuelLiters = fuelLiters
        self.avgLitersPer100 = avgLitersPer100
    }
}

public struct Trip: Identifiable, Sendable, Codable {
    public var id: UUID
    public var start: Date
    public var end: Date?
    public var rows: [TripRow]
    public var summary: TripSummary

    public init(id: UUID = UUID(), start: Date, end: Date? = nil, rows: [TripRow] = [],
                summary: TripSummary = TripSummary()) {
        self.id = id
        self.start = start
        self.end = end
        self.rows = rows
        self.summary = summary
    }
}

public struct TripSummaryRef: Sendable, Codable, Identifiable {
    public var id: UUID
    public var start: Date
    public var summary: TripSummary

    public init(id: UUID, start: Date, summary: TripSummary) {
        self.id = id
        self.start = start
        self.summary = summary
    }
}

public enum TripEvent: Sendable {
    case started(UUID)
    case ended(Trip)
}

/// Auto start: engine running 10 s. Auto end: off/disconnected 60 s. 1 Hz rows (last value per second).
///
/// - The trip starts at the moment the engine was first seen running; samples from that 10 s warm-up are kept.
/// - Samples received while the engine is not running are held back; they are committed if the engine runs
///   again, and dropped if the trip ends. The trip ends at the moment the engine stopped running.
/// - Call `tick(engine:now:)` periodically (e.g. on the 2 Hz staleness tick) so a trip also ends when no
///   samples arrive at all (disconnected).
/// - Summary: maxRPM / maxCoolant / minVoltage from every committed sample; distance integrates speed
///   (trapezoid) only across gaps <= `maxSpeedGap`; nil when there is nothing real to report.
public struct TripRecorder: Sendable {
    public static let startAfter: Duration = .seconds(10)
    public static let endAfter: Duration = .seconds(60)
    /// Speed samples further apart than this are not integrated (no invented distance).
    public static let maxSpeedGap: TimeInterval = 5

    private var current: Trip?
    private var runningSince: Date?
    private var notRunningSince: Date?
    /// Samples not yet committed (warm-up before start, or the tail while the engine is not running).
    private var held: [Sample] = []
    /// Row being built for one wall-clock second.
    private var pendingSecond: Int64?
    private var pendingValues: [MetricKey: Double] = [:]
    private var maxRPM: Double?
    private var maxCoolant: Double?
    private var minVoltage: Double?
    private var distanceKm: Double?
    private var lastSpeed: (value: Double, date: Date)?
    private var fuelLiters: Double?
    /// Km driven while fuel was measured (the distance the average is based on).
    private var fuelKm: Double = 0

    public init() {}

    /// The trip in progress (rows flushed so far), if any.
    public var currentTrip: Trip? { current }

    public mutating func apply(_ s: Sample, engine: EngineStatus, now: Date) -> TripEvent? {
        let event = tick(engine: engine, now: now)
        guard s.value.isFinite else { return event }
        if case .ended? = event { return event }   // the sample belongs to no trip
        if current != nil && engine == .running {
            commitHeld()
            record(s)
        } else if current != nil || engine == .running {
            held.append(s)
        }
        return event
    }

    /// Advances the start / end state machine without a sample.
    public mutating func tick(engine: EngineStatus, now: Date) -> TripEvent? {
        if engine == .running {
            notRunningSince = nil
            if runningSince == nil { runningSince = now }
            if current == nil, let since = runningSince, now.timeIntervalSince(since) >= Self.startAfter.timeInterval {
                let trip = Trip(start: since)
                current = trip
                commitHeld()
                return .started(trip.id)
            }
            if current != nil { commitHeld() }
            return nil
        }
        runningSince = nil
        guard current != nil else {
            held.removeAll()
            fuelLiters = nil
            fuelKm = 0
            return nil
        }
        if notRunningSince == nil { notRunningSince = now }
        if let since = notRunningSince, now.timeIntervalSince(since) >= Self.endAfter.timeInterval {
            held.removeAll()
            let trip = finish(end: since)
            return trip.map { .ended($0) }
        }
        return nil
    }

    /// Adds one step of the calibrated fuel model. Call after `tick`; counts only while the engine is running,
    /// including the warm-up before the trip is confirmed.
    public mutating func addFuel(liters: Double, km: Double) {
        guard runningSince != nil, liters.isFinite, km.isFinite else { return }
        fuelLiters = (fuelLiters ?? 0) + Swift.max(0, liters)
        fuelKm += Swift.max(0, km)
    }

    public mutating func forceEnd(now: Date) -> Trip? {
        guard current != nil else {
            resetAll()
            return nil
        }
        commitHeld()
        return finish(end: now)
    }

    // MARK: - Private

    private mutating func commitHeld() {
        guard !held.isEmpty else { return }
        let samples = held.sorted { $0.date < $1.date }
        held.removeAll()
        for s in samples { record(s) }
    }

    private mutating func record(_ s: Sample) {
        let second = Int64(s.date.timeIntervalSince1970.rounded(.down))
        if let p = pendingSecond, p != second {
            if second < p { return }   // out of order across a row boundary: drop, rows stay ordered
            flushPending()
        }
        pendingSecond = second
        pendingValues[s.key] = s.value

        switch s.key {
        case .standard(.rpm): maxRPM = Swift.max(maxRPM ?? s.value, s.value)
        case .standard(.coolant): maxCoolant = Swift.max(maxCoolant ?? s.value, s.value)
        case .standard(.voltage): minVoltage = Swift.min(minVoltage ?? s.value, s.value)
        case .standard(.speed):
            if let last = lastSpeed {
                let dt = s.date.timeIntervalSince(last.date)
                if dt > 0 && dt <= Self.maxSpeedGap {
                    let km = (last.value + s.value) / 2 * dt / 3600
                    distanceKm = (distanceKm ?? 0) + km
                }
            }
            if lastSpeed == nil || s.date >= lastSpeed!.date { lastSpeed = (s.value, s.date) }
        default: break
        }
    }

    private mutating func flushPending() {
        guard let p = pendingSecond, !pendingValues.isEmpty else { return }
        current?.rows.append(TripRow(date: Date(timeIntervalSince1970: TimeInterval(p)), values: pendingValues))
        pendingSecond = nil
        pendingValues = [:]
    }

    private mutating func finish(end: Date) -> Trip? {
        flushPending()
        guard var trip = current else {
            resetAll()
            return nil
        }
        let endDate = Swift.max(end, trip.start)
        trip.end = endDate
        trip.summary = TripSummary(
            duration: .seconds(endDate.timeIntervalSince(trip.start)),
            distanceKm: distanceKm, maxRPM: maxRPM, maxCoolant: maxCoolant, minVoltage: minVoltage,
            fuelLiters: fuelLiters,
            avgLitersPer100: fuelLiters.flatMap { fuelKm >= FuelTracker.minTripKm ? $0 / fuelKm * 100 : nil })
        resetAll()
        return trip
    }

    private mutating func resetAll() {
        self = TripRecorder()
    }
}

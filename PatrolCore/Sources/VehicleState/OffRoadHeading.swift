import Foundation

/// Raw `CLLocation` values. Negative speed, course or accuracy = invalid, as in CoreLocation.
public struct PhoneLocation: Sendable, Equatable {
    public var date: Date
    public var speedMps, speedAccuracy, courseDegrees, courseAccuracy, altitudeMeters, verticalAccuracy: Double

    public init(
        date: Date, speedMps: Double, speedAccuracy: Double, courseDegrees: Double,
        courseAccuracy: Double, altitudeMeters: Double, verticalAccuracy: Double
    ) {
        self.date = date
        self.speedMps = speedMps
        self.speedAccuracy = speedAccuracy
        self.courseDegrees = courseDegrees
        self.courseAccuracy = courseAccuracy
        self.altitudeMeters = altitudeMeters
        self.verticalAccuracy = verticalAccuracy
    }

    /// Nil when invalid or older than 3 s; never 0 for unknown.
    func validSpeedKmh(now: Date) -> Double? {
        guard speedMps.isFinite, speedMps >= 0, speedAccuracy >= 0, isRecent(now, 3) else { return nil }
        return speedMps * 3.6
    }

    /// Nil when the vertical accuracy is invalid or over 50 m, or the fix is older than 10 s.
    func validAltitude(now: Date) -> Double? {
        guard altitudeMeters.isFinite, verticalAccuracy > 0, verticalAccuracy <= 50, isRecent(now, 10) else { return nil }
        return altitudeMeters
    }

    func validCourse(now: Date) -> Double? {
        guard courseDegrees.isFinite, courseDegrees >= 0, (0...20).contains(courseAccuracy), isRecent(now, 3) else { return nil }
        return courseDegrees
    }

    private func isRecent(_ now: Date, _ limit: TimeInterval) -> Bool {
        abs(now.timeIntervalSince(date)) <= limit
    }
}

/// Raw `CLHeading` values. Negative = invalid. Only true heading: magnetic is never shown as true.
public struct PhoneCompass: Sendable, Equatable {
    public var date: Date
    public var trueHeading, accuracy: Double

    public init(date: Date, trueHeading: Double, accuracy: Double) {
        self.date = date
        self.trueHeading = trueHeading
        self.accuracy = accuracy
    }
}

public struct HeadingResult: Sendable, Equatable {
    public enum Source: Sendable, Equatable { case gps, compass }

    /// 0..<360 from true north.
    public var degrees: Double
    public var source: Source
    public var isInaccurate: Bool

    public init(degrees: Double, source: Source, isInaccurate: Bool) {
        self.degrees = degrees
        self.source = source
        self.isInaccurate = isInaccurate
    }
}

/// GPS course while moving, else the compass, else nil ("--").
public struct OffRoadHeading: Sendable {
    /// On at 8 km/h, off below 5.
    private var isMoving = false

    public init() {}

    public mutating func resolve(location: PhoneLocation?, compass: PhoneCompass?, now: Date) -> HeadingResult? {
        if let speed = location?.validSpeedKmh(now: now) {
            isMoving = speed >= (isMoving ? 5 : 8)
        } else {
            isMoving = false
        }
        if isMoving, let course = location?.validCourse(now: now) {
            return HeadingResult(degrees: Self.wrapped(course), source: .gps, isInaccurate: false)
        }
        // No age limit: iOS sends a new heading only when it changes.
        guard let compass, compass.trueHeading.isFinite, compass.trueHeading >= 0, compass.accuracy >= 0 else { return nil }
        return HeadingResult(
            degrees: Self.wrapped(compass.trueHeading), source: .compass, isInaccurate: compass.accuracy > 20
        )
    }

    /// Eight-point name, e.g. 245 = "SW". Empty for a non-finite value.
    public static func cardinal(_ degrees: Double) -> String {
        guard degrees.isFinite else { return "" }
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        return names[Int((wrapped(degrees) / 45).rounded()) % 8]
    }

    /// Whole degrees 0...359 for display (359.7 shows 0, not 360).
    public static func wholeDegrees(_ degrees: Double) -> Int {
        guard degrees.isFinite else { return 0 }
        return Int(wrapped(degrees).rounded()) % 360
    }

    private static func wrapped(_ degrees: Double) -> Double {
        let d = degrees.truncatingRemainder(dividingBy: 360)
        return d < 0 ? d + 360 : d
    }
}

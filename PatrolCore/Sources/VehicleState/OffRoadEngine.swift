import Foundation

/// User-chosen angles; off by default. Never a vehicle limit. Values stay within 5...45.
public struct TiltWarning: Sendable, Equatable, Codable {
    public static let range: ClosedRange<Double> = 5...45
    public static let step: Double = 5

    public var enabled: Bool
    public var roll: Double { didSet { roll = Self.clamped(roll) } }
    public var pitch: Double { didSet { pitch = Self.clamped(pitch) } }

    public init(enabled: Bool = false, roll: Double = 25, pitch: Double = 25) {
        self.enabled = enabled
        self.roll = Self.clamped(roll)
        self.pitch = Self.clamped(pitch)
    }

    private enum CodingKeys: String, CodingKey { case enabled, roll, pitch }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            enabled: try c.decode(Bool.self, forKey: .enabled),
            roll: try c.decode(Double.self, forKey: .roll),
            pitch: try c.decode(Double.self, forKey: .pitch)
        )
    }

    private static func clamped(_ v: Double) -> Double {
        v.isFinite ? min(max(v, range.lowerBound), range.upperBound) : 25
    }
}

/// Gravity in screen axes with the vehicle on level ground.
public struct StoredLevel: Sendable, Equatable, Codable {
    public var gravity: Vector3
    public var date: Date

    public init(gravity: Vector3, date: Date) {
        self.gravity = gravity
        self.date = date
    }
}

public struct OffRoadConfig: Sendable, Equatable, Codable {
    /// Keyed by `MountOrientation.rawValue`.
    public var levels: [String: StoredLevel]
    public var warning: TiltWarning

    public init(levels: [String: StoredLevel] = [:], warning: TiltWarning = TiltWarning()) {
        self.levels = levels
        self.warning = warning
    }
}

public enum LevelState: Sendable, Equatable { case notSet, set(Date), capturing, phoneMoved }
public enum LevelResult: Sendable, Equatable { case saved, moving, notSteady }

/// Nil = "--".
public struct PhoneReadings: Sendable, Equatable {
    public var attitude: Attitude?
    public var heading: HeadingResult?
    public var altitudeMeters, gpsSpeedKmh: Double?
    public var level: LevelState
    public var max: TiltMax
    public var rollWarning, pitchWarning: Bool
    /// The engine cannot know this and always gives false; the sensor service sets it in demo.
    public var isSimulated: Bool

    public init(
        attitude: Attitude? = nil, heading: HeadingResult? = nil, altitudeMeters: Double? = nil,
        gpsSpeedKmh: Double? = nil, level: LevelState = .notSet, max: TiltMax = TiltMax(),
        rollWarning: Bool = false, pitchWarning: Bool = false, isSimulated: Bool = false
    ) {
        self.attitude = attitude
        self.heading = heading
        self.altitudeMeters = altitudeMeters
        self.gpsSpeedKmh = gpsSpeedKmh
        self.level = level
        self.max = max
        self.rollWarning = rollWarning
        self.pitchWarning = pitchWarning
        self.isSimulated = isSimulated
    }
}

/// Turns raw phone sensor values into what the off-road screen shows.
public struct OffRoadEngine: Sendable {
    private static let motionTimeout: TimeInterval = 1
    private static let captureWindow: TimeInterval = 1
    /// After a filter restart (screen opened, phone rotated) the first values are not counted in max or warnings.
    private static let settleTime: TimeInterval = 1

    public var config: OffRoadConfig {
        didSet {
            if config.warning != oldValue.warning { clearWarnings() }
        }
    }

    private var orientation = MountOrientation.portrait
    private var filter = GravityFilter()
    private var gravity: Vector3?
    private var gravityDate: Date?
    private var isFlat = false
    /// Raw samples of the running Set level; nil when not capturing.
    private var capture: [(date: Date, gravity: Vector3)]?
    private var location: PhoneLocation?
    private var compass: PhoneCompass?
    private var heading = OffRoadHeading()
    private var tiltMax = TiltMax()
    private var rollWarning = false
    private var pitchWarning = false

    public init(config: OffRoadConfig) {
        self.config = config
    }

    /// A change restarts the filter and cancels a running Set level.
    public mutating func setOrientation(_ o: MountOrientation) {
        guard o != orientation else { return }
        orientation = o
        filter.reset()
        gravity = nil
        gravityDate = nil
        capture = nil
        clearWarnings()
    }

    // MARK: Input

    /// `CMDeviceMotion.gravity` in device axes. Invalid vectors count as no data.
    public mutating func add(gravity device: Vector3, at date: Date) {
        guard let raw = OffRoadAttitude.screenVector(device, orientation).normalised else { return }
        let filtered = filter.add(raw, at: date)
        gravity = filtered
        gravityDate = date
        isFlat = OffRoadAttitude.defaultLevel(for: filtered, wasFlat: isFlat).isFlat
        if capture != nil {
            capture?.removeAll { date.timeIntervalSince($0.date) > Self.captureWindow }
            capture?.append((date, raw))
        }

        guard let attitude = currentAttitude else {
            clearWarnings()
            return
        }
        guard let start = filter.startedAt, date.timeIntervalSince(start) >= Self.settleTime else { return }
        if capture == nil { tiltMax.add(attitude) }
        let warning = config.warning
        rollWarning = Self.isOver(attitude.rollDegrees, limit: warning.roll, wasOn: rollWarning)
        pitchWarning = Self.isOver(attitude.pitchDegrees, limit: warning.pitch, wasOn: pitchWarning)
    }

    public mutating func add(location: PhoneLocation) {
        self.location = location
        // Keeps the 8/5 km/h switch up to date; `readings` works on a copy.
        _ = heading.resolve(location: location, compass: compass, now: location.date)
    }

    public mutating func add(compass: PhoneCompass) {
        self.compass = compass
    }

    // MARK: Level

    public mutating func beginLevel(at date: Date) {
        capture = []
    }

    /// Call about 1 s after `beginLevel`. Unknown speed is allowed. Only `.saved` changes anything.
    public mutating func finishLevel(at date: Date, vehicleSpeedKmh: Double?) -> LevelResult {
        let samples = (capture ?? []).filter { abs(date.timeIntervalSince($0.date)) <= Self.captureWindow }
        capture = nil
        let speeds = [vehicleSpeedKmh, location?.validSpeedKmh(now: date)].compactMap { $0 }
        if speeds.contains(where: { $0 > 3 }) { return .moving }

        let sum = samples.reduce(Vector3(x: 0, y: 0, z: 0)) { $0 + $1.gravity }
        guard samples.count >= 20,
              let mean = (sum * (1 / Double(samples.count))).normalised,
              samples.allSatisfy({ $0.gravity.angleDegrees(to: mean) <= 2 }),
              // A level that can never give an angle (screen edge vertical) is not worth saving.
              OffRoadAttitude.attitude(gravity: mean, level: mean) != nil
        else { return .notSteady }

        config.levels[orientation.rawValue] = StoredLevel(gravity: mean, date: date)
        clearSession()
        return .saved
    }

    /// Forgets the level of the current orientation only.
    public mutating func resetLevel() {
        config.levels[orientation.rawValue] = nil
        capture = nil
        clearSession()
    }

    // MARK: Max

    /// Returns the old values for Undo.
    public mutating func resetMax() -> TiltMax {
        defer { tiltMax = TiltMax() }
        return tiltMax
    }

    /// Undo. Keeps any larger tilt reached since the reset.
    public mutating func restoreMax(_ old: TiltMax) {
        tiltMax = TiltMax(
            left: max(old.left, tiltMax.left), right: max(old.right, tiltMax.right),
            up: max(old.up, tiltMax.up), down: max(old.down, tiltMax.down)
        )
    }

    // MARK: Output

    public func readings(at now: Date) -> PhoneReadings {
        let isLive = gravityDate.map { abs(now.timeIntervalSince($0)) <= Self.motionTimeout } ?? false
        var headingNow = heading
        return PhoneReadings(
            attitude: isLive ? currentAttitude : nil,
            heading: headingNow.resolve(location: location, compass: compass, now: now),
            altitudeMeters: location?.validAltitude(now: now),
            gpsSpeedKmh: location?.validSpeedKmh(now: now),
            level: levelState,
            max: tiltMax,
            rollWarning: isLive && config.warning.enabled && rollWarning,
            pitchWarning: isLive && config.warning.enabled && pitchWarning
        )
    }

    // MARK: Private

    private var storedLevel: StoredLevel? {
        guard let level = config.levels[orientation.rawValue], level.gravity.normalised != nil else { return nil }
        return level
    }

    /// Over 60 degrees from the stored level: the phone moved in its mount, not the vehicle.
    private var isPhoneMoved: Bool {
        guard let gravity, let level = storedLevel?.gravity.normalised else { return false }
        return gravity.angleDegrees(to: level) > 60
    }

    private var levelState: LevelState {
        if capture != nil { return .capturing }
        guard let stored = storedLevel else { return .notSet }
        return isPhoneMoved ? .phoneMoved : .set(stored.date)
    }

    private var currentAttitude: Attitude? {
        guard let gravity, !isPhoneMoved else { return nil }
        let level = storedLevel?.gravity ?? OffRoadAttitude.defaultLevel(for: gravity, wasFlat: isFlat).level
        return OffRoadAttitude.attitude(gravity: gravity, level: level)
    }

    /// On at the limit, off below limit - 2.
    private static func isOver(_ angle: Double, limit: Double, wasOn: Bool) -> Bool {
        abs(angle) >= (wasOn ? limit - 2 : limit)
    }

    private mutating func clearWarnings() {
        rollWarning = false
        pitchWarning = false
    }

    private mutating func clearSession() {
        tiltMax = TiltMax()
        clearWarnings()
    }
}

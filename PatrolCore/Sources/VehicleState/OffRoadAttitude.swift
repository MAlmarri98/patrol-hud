import Foundation

// Off-road tilt maths (PLAN 11.3). Foundation only.
//
// Screen axes: x = right, y = up, z = toward the viewer. The viewer is the driver looking forward,
// so +z points to the rear of the vehicle.
//
// Sign convention, used everywhere:
//   roll  + = right side low, - = left side low
//   pitch + = nose up,        - = nose down

/// A vector in G (gravity) or a unit direction.
public struct Vector3: Sendable, Equatable, Codable {
    public var x, y, z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    func dot(_ o: Vector3) -> Double { x * o.x + y * o.y + z * o.z }

    func cross(_ o: Vector3) -> Vector3 {
        Vector3(x: y * o.z - z * o.y, y: z * o.x - x * o.z, z: x * o.y - y * o.x)
    }

    static func + (a: Vector3, b: Vector3) -> Vector3 { Vector3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    static func - (a: Vector3, b: Vector3) -> Vector3 { a + b * -1 }
    static func * (a: Vector3, k: Double) -> Vector3 { Vector3(x: a.x * k, y: a.y * k, z: a.z * k) }

    var length: Double { dot(self).squareRoot() }

    /// Unit vector, or nil for a non-finite or near-zero input.
    var normalised: Vector3? {
        let l = length
        guard l.isFinite, l > 0.1 else { return nil }
        return self * (1 / l)
    }

    /// Angle between two unit vectors.
    func angleDegrees(to o: Vector3) -> Double {
        atan2(cross(o).length, dot(o)) * 180 / .pi
    }
}

/// `UIInterfaceOrientation` names. Interface landscapeRight = top of the phone to the left.
public enum MountOrientation: String, Sendable, Codable, CaseIterable {
    case portrait, landscapeLeft, landscapeRight
}

/// Degrees. Roll + = right side low, pitch + = nose up.
public struct Attitude: Sendable, Equatable {
    public var rollDegrees, pitchDegrees: Double

    public init(rollDegrees: Double, pitchDegrees: Double) {
        self.rollDegrees = rollDegrees
        self.pitchDegrees = pitchDegrees
    }
}

public enum OffRoadAttitude {
    /// Device axes (`CMDeviceMotion.gravity`) to screen axes.
    public static func screenVector(_ device: Vector3, _ o: MountOrientation) -> Vector3 {
        switch o {
        case .portrait: device
        case .landscapeRight: Vector3(x: -device.y, y: device.x, z: device.z)
        case .landscapeLeft: Vector3(x: device.y, y: -device.x, z: device.z)
        }
    }

    /// Inverse of `screenVector`, for the demo.
    static func deviceVector(_ screen: Vector3, _ o: MountOrientation) -> Vector3 {
        switch o {
        case .portrait: screen
        case .landscapeRight: Vector3(x: screen.y, y: -screen.x, z: screen.z)
        case .landscapeLeft: Vector3(x: -screen.y, y: screen.x, z: screen.z)
        }
    }

    /// Tilt of `gravity` measured from `level`; both in screen axes. Nil when the screen's horizontal
    /// edge was near vertical at level, because left and right are then undefined.
    /// The phone must face straight back: a mount turned toward the driver mixes roll and pitch.
    public static func attitude(gravity: Vector3, level: Vector3) -> Attitude? {
        guard let g = gravity.normalised, let l = level.normalised else { return nil }
        let up = l * -1
        let edge = Vector3(x: 1, y: 0, z: 0)
        let horizontal = edge - up * edge.dot(up)
        guard horizontal.length >= 0.3, let right = horizontal.normalised else { return nil }
        let back = right.cross(up)
        return Attitude(
            rollDegrees: atan2(g.dot(right), -g.dot(up)) * 180 / .pi,
            pitchDegrees: asin(min(max(g.dot(back), -1), 1)) * 180 / .pi
        )
    }

    /// Reference used before the first Set level: upright, or flat face up. The switch has hysteresis.
    public static func defaultLevel(for gravity: Vector3, wasFlat: Bool) -> (level: Vector3, isFlat: Bool) {
        let isFlat = wasFlat ? gravity.z <= -0.7 : gravity.z < -0.9
        return (isFlat ? Vector3(x: 0, y: 0, z: -1) : Vector3(x: 0, y: -1, z: 0), isFlat)
    }
}

/// Time-based low-pass (tau 0.5 s): steady over bumps, 90% of a step in about 1.15 s.
public struct GravityFilter: Sendable {
    static let tau: TimeInterval = 0.5
    static let maxGap: TimeInterval = 1

    private var value: Vector3?
    private var last: Date?
    /// When the filter last restarted from a raw value.
    private(set) var startedAt: Date?

    public init() {}

    /// Returns the filtered unit vector. Restarts from the raw value after a gap.
    public mutating func add(_ g: Vector3, at date: Date) -> Vector3 {
        guard let raw = g.normalised else { return value ?? g }
        guard let old = value, let last, abs(date.timeIntervalSince(last)) <= Self.maxGap else {
            return restart(raw, at: date)
        }
        let dt = date.timeIntervalSince(last)
        guard dt > 0 else { return old }
        let alpha = 1 - exp(-dt / Self.tau)
        guard let next = (old + (raw - old) * alpha).normalised else { return restart(raw, at: date) }
        value = next
        self.last = date
        return next
    }

    public mutating func reset() { self = GravityFilter() }

    private mutating func restart(_ raw: Vector3, at date: Date) -> Vector3 {
        value = raw
        last = date
        startedAt = date
        return raw
    }
}

/// Whole-degree display that keeps the shown number until the value is 0.6 away. Nil clears it.
public struct HeldDegree: Sendable, Equatable {
    private var shown: Int?

    public init() {}

    public mutating func show(_ value: Double?) -> Int? {
        guard let value, value.isFinite, abs(value) < 100_000 else {
            shown = nil
            return nil
        }
        if let shown, abs(value - Double(shown)) < 0.6 - 1e-9 { return shown }
        shown = Int(value.rounded())
        return shown
    }
}

/// Largest tilt this session, all positive degrees. Left/right = the lower side, up/down = the nose.
public struct TiltMax: Sendable, Equatable {
    public var left, right, up, down: Double

    public init(left: Double = 0, right: Double = 0, up: Double = 0, down: Double = 0) {
        self.left = left
        self.right = right
        self.up = up
        self.down = down
    }

    public mutating func add(_ a: Attitude) {
        left = max(left, -a.rollDegrees)
        right = max(right, a.rollDegrees)
        up = max(up, a.pitchDegrees)
        down = max(down, -a.pitchDegrees)
    }
}

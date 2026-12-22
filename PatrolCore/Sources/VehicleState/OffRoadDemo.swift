import Foundation

/// SIMULATED off-road values for demo mode only. Not sensor data: anything fed from here must be shown
/// with the DEMO tag (`PhoneReadings.isSimulated = true`).
///
/// A 60 s loop: 12 s parked on level ground (so Set level can be tried), then a slow uneven track.
public enum OffRoadDemo {
    static let cycle: TimeInterval = 60

    /// Simulated gravity in device axes, for a phone upright in `orientation`. Pass the orientation given to
    /// the engine, otherwise landscape reads as a 90 degree roll.
    public static func gravity(at t: TimeInterval, orientation: MountOrientation = .portrait) -> Vector3 {
        let a = attitude(at: t)
        let roll = a.rollDegrees * .pi / 180
        let pitch = a.pitchDegrees * .pi / 180
        return OffRoadAttitude.deviceVector(
            Vector3(x: sin(roll) * cos(pitch), y: -cos(roll) * cos(pitch), z: sin(pitch)), orientation
        )
    }

    /// Simulated GPS fix.
    public static func location(at date: Date, start: Date) -> PhoneLocation {
        let t = date.timeIntervalSince(start)
        return PhoneLocation(
            date: date,
            speedMps: drive(t) * (16 + 5 * sin(t / 6)) / 3.6,
            speedAccuracy: 0.5,
            courseDegrees: direction(t),
            courseAccuracy: 5,
            altitudeMeters: 420 + 35 * sin(t / 90),
            verticalAccuracy: 6
        )
    }

    /// Simulated compass, so the heading also has a value while parked.
    public static func compass(at date: Date, start: Date) -> PhoneCompass {
        PhoneCompass(date: date, trueHeading: direction(date.timeIntervalSince(start)), accuracy: 10)
    }

    /// The tilt behind `gravity(at:)`: at most 20 degrees of roll and 16 of pitch.
    static func attitude(at t: TimeInterval) -> Attitude {
        let d = drive(t)
        return Attitude(
            rollDegrees: d * (14 * sin(t / 2.7) + 6 * sin(t / 1.3)),
            pitchDegrees: d * (11 * sin(t / 3.9 + 1) + 5 * sin(t / 1.7))
        )
    }

    private static func direction(_ t: TimeInterval) -> Double { 245 + 40 * sin(t / 40) }

    /// 0 while parked, 1 while driving, with 6 s ramps.
    private static func drive(_ t: TimeInterval) -> Double {
        let s = t - (t / cycle).rounded(.down) * cycle
        let ramp = min(max(min((s - 12) / 6, (cycle - s) / 6), 0), 1)
        return ramp * ramp * (3 - 2 * ramp)
    }
}

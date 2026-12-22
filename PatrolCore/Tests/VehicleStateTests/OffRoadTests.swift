import Foundation
import Testing
@testable import VehicleState

@Suite struct OffRoadTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let upright = Vector3(x: 0, y: -1, z: 0)
    private let flat = Vector3(x: 0, y: 0, z: -1)

    private func rad(_ d: Double) -> Double { d * .pi / 180 }
    private func at(_ t: Double) -> Date { t0.addingTimeInterval(t) }

    /// Screen gravity for a vehicle tilt with the screen leaned back by `lean` (0 upright, 90 flat).
    private func screen(roll: Double = 0, pitch: Double = 0, lean: Double = 0) -> Vector3 {
        let x = sin(rad(roll)) * cos(rad(pitch))
        let down = cos(rad(roll)) * cos(rad(pitch))
        let back = sin(rad(pitch))
        let c = cos(rad(lean)), s = sin(rad(lean))
        // Leaned back: the top edge moves away from the driver.
        return Vector3(x: x, y: -down * c - back * s, z: back * c - down * s)
    }

    private func device(_ s: Vector3, _ o: MountOrientation = .portrait) -> Vector3 { OffRoadAttitude.deviceVector(s, o) }

    /// 30 Hz constant gravity from `from` for `seconds`, both ends included.
    private func feed(_ e: inout OffRoadEngine, _ g: Vector3, from: Double, seconds: Double) {
        for i in 0...Int((seconds * 30).rounded()) { e.add(gravity: g, at: at(from + Double(i) / 30)) }
    }

    private func fix(
        _ t: Double = 0, kmh: Double = 0, speedAccuracy: Double = 1, course: Double = 90, courseAccuracy: Double = 5,
        altitude: Double = 100, vertical: Double = 5
    ) -> PhoneLocation {
        PhoneLocation(
            date: at(t), speedMps: kmh / 3.6, speedAccuracy: speedAccuracy, courseDegrees: course,
            courseAccuracy: courseAccuracy, altitudeMeters: altitude, verticalAccuracy: vertical
        )
    }

    // MARK: Axes and angles

    @Test func screenAxes() {
        #expect(OffRoadAttitude.screenVector(upright, .portrait) == upright)
        // Top of the phone to the left: gravity is along device -x.
        #expect(OffRoadAttitude.screenVector(Vector3(x: -1, y: 0, z: 0), .landscapeRight) == upright)
        #expect(OffRoadAttitude.screenVector(Vector3(x: 1, y: 0, z: 0), .landscapeLeft) == upright)
        for o in MountOrientation.allCases {
            let v = Vector3(x: 0.1, y: 0.2, z: 0.3)
            #expect(OffRoadAttitude.screenVector(device(v, o), o) == v)
            #expect(OffRoadAttitude.screenVector(flat, o).z == -1)
        }
    }

    /// Raw device vectors written by hand, not through the helpers.
    @Test(arguments: [
        (MountOrientation.portrait, Vector3(x: 0.5, y: -0.866, z: 0), 30.0, 0.0),
        (.portrait, Vector3(x: 0, y: -0.866, z: 0.5), 0, 30),
        (.landscapeRight, Vector3(x: -0.866, y: -0.5, z: 0), 30, 0),
        (.landscapeRight, Vector3(x: -0.866, y: 0, z: 0.5), 0, 30),
        (.landscapeLeft, Vector3(x: 0.866, y: 0.5, z: 0), 30, 0),
        (.landscapeLeft, Vector3(x: 0.866, y: 0, z: 0.5), 0, 30),
    ])
    func signsUpright(_ o: MountOrientation, _ g: Vector3, _ roll: Double, _ pitch: Double) throws {
        let a = try #require(OffRoadAttitude.attitude(gravity: OffRoadAttitude.screenVector(g, o), level: upright))
        #expect(abs(a.rollDegrees - roll) < 0.1)
        #expect(abs(a.pitchDegrees - pitch) < 0.1)
    }

    @Test func signsFlat() throws {
        let right = try #require(OffRoadAttitude.attitude(gravity: Vector3(x: 0.5, y: 0, z: -0.866), level: flat))
        #expect(abs(right.rollDegrees - 30) < 0.1 && abs(right.pitchDegrees) < 0.1)
        // Nose up: gravity moves to the bottom edge of the screen, the driver's side.
        let up = try #require(OffRoadAttitude.attitude(gravity: Vector3(x: 0, y: -0.5, z: -0.866), level: flat))
        #expect(abs(up.pitchDegrees - 30) < 0.1 && abs(up.rollDegrees) < 0.1)
    }

    @Test(arguments: [0.0, 20, 45, 90])
    func leanedMount(_ lean: Double) throws {
        let level = screen(lean: lean)
        for (roll, pitch) in [(0.0, 0.0), (30, 0), (-30, 0), (0, 25), (0, -25), (20, 15)] {
            let a = try #require(OffRoadAttitude.attitude(gravity: screen(roll: roll, pitch: pitch, lean: lean), level: level))
            #expect(abs(a.rollDegrees - roll) < 0.1)
            #expect(abs(a.pitchDegrees - pitch) < 0.1)
        }
    }

    @Test func undefinedIsNil() {
        #expect(OffRoadAttitude.attitude(gravity: upright, level: Vector3(x: 1, y: 0, z: 0)) == nil)
        #expect(OffRoadAttitude.attitude(gravity: Vector3(x: 0, y: 0, z: 0), level: upright) == nil)
        #expect(OffRoadAttitude.attitude(gravity: Vector3(x: .nan, y: 0, z: 0), level: upright) == nil)
    }

    @Test func defaultLevelHysteresis() {
        func isFlat(_ z: Double, _ was: Bool) -> Bool {
            OffRoadAttitude.defaultLevel(for: Vector3(x: 0, y: 0, z: z), wasFlat: was).isFlat
        }
        #expect(!isFlat(-0.85, false))
        #expect(isFlat(-0.95, false))
        #expect(isFlat(-0.75, true))
        #expect(!isFlat(-0.65, true))
        #expect(OffRoadAttitude.defaultLevel(for: flat, wasFlat: false).level == flat)
        #expect(OffRoadAttitude.defaultLevel(for: upright, wasFlat: true).level == upright)
    }

    // MARK: Filter and display

    private func roll(_ v: Vector3) -> Double { OffRoadAttitude.attitude(gravity: v, level: upright)?.rollDegrees ?? .nan }

    @Test func filterIgnoresBumpsButFollowsSteps() {
        var spike = GravityFilter()
        var peak = 0.0
        for i in 0...120 {
            let bump = (30..<33).contains(i)
            peak = max(peak, roll(spike.add(screen(roll: bump ? 10 : 0), at: at(Double(i) / 30))))
        }
        #expect(peak > 0 && peak < 2)

        var step = GravityFilter()
        _ = step.add(upright, at: at(0))
        var value = 0.0
        for i in 1...36 { value = roll(step.add(screen(roll: 10), at: at(Double(i) / 30))) }
        #expect(value > 9 && value < 10)
    }

    @Test func filterRestartsAfterGap() {
        var f = GravityFilter()
        _ = f.add(upright, at: at(0))
        #expect(roll(f.add(screen(roll: 10), at: at(0.9))) < 9)
        #expect(abs(roll(f.add(screen(roll: 20), at: at(2))) - 20) < 1e-6)
        f.reset()
        #expect(abs(roll(f.add(screen(roll: -5), at: at(2.01))) + 5) < 1e-6)
    }

    @Test func heldDegree() {
        var h = HeldDegree()
        #expect(h.show(5.2) == 5)
        #expect(h.show(5.59) == 5)
        #expect(h.show(4.41) == 5)
        #expect(h.show(5.6) == 6)
        #expect(h.show(5.5) == 6)
        #expect(h.show(nil) == nil)
        #expect(h.show(5.4) == 5)
        #expect(h.show(.nan) == nil)
    }

    // MARK: Level

    @Test func levelPerOrientation() {
        var e = OffRoadEngine(config: OffRoadConfig())
        feed(&e, screen(lean: 20), from: 0, seconds: 2)
        #expect(e.readings(at: at(2)).level == .notSet)
        #expect(abs((e.readings(at: at(2)).attitude?.pitchDegrees ?? 0) + 20) < 0.1)
        #expect(e.readings(at: at(2)).max.down > 19)

        e.beginLevel(at: at(2))
        #expect(e.readings(at: at(2)).level == .capturing)
        feed(&e, screen(lean: 20), from: 2, seconds: 1)
        #expect(e.finishLevel(at: at(3), vehicleSpeedKmh: nil) == .saved)
        let r = e.readings(at: at(3))
        #expect(r.level == .set(at(3)))
        #expect(abs(r.attitude?.pitchDegrees ?? 99) < 0.01)
        #expect(r.max == TiltMax())
        feed(&e, screen(roll: 30, lean: 20), from: 3, seconds: 6)
        #expect(abs((e.readings(at: at(9)).attitude?.rollDegrees ?? 0) - 30) < 0.1)

        e.setOrientation(.landscapeRight)
        #expect(e.readings(at: at(9)).level == .notSet)
        #expect(e.readings(at: at(9)).attitude == nil)
        feed(&e, device(screen(), .landscapeRight), from: 9, seconds: 1)
        e.resetLevel()
        e.setOrientation(.portrait)
        #expect(e.readings(at: at(10)).level == .set(at(3)))
        e.resetLevel()
        #expect(e.readings(at: at(10)).level == .notSet)
        #expect(e.config.levels.isEmpty)
    }

    @Test func levelRefused() {
        var e = OffRoadEngine(config: OffRoadConfig())
        func attempt(_ e: inout OffRoadEngine, from t: Double, speed: Double?, _ g: (Int) -> Vector3, count: Int = 31) -> LevelResult {
            e.beginLevel(at: at(t))
            for i in 0..<count { e.add(gravity: g(i), at: at(t + Double(i) / 30)) }
            return e.finishLevel(at: at(t + 1), vehicleSpeedKmh: speed)
        }
        #expect(attempt(&e, from: 0, speed: 3.5, { _ in upright }) == .moving)
        #expect(attempt(&e, from: 2, speed: 0, { i in screen(roll: i % 2 == 0 ? 3 : -3) }) == .notSteady)
        #expect(attempt(&e, from: 4, speed: 0, { _ in upright }, count: 15) == .notSteady)
        #expect(attempt(&e, from: 6, speed: 0, { _ in upright }, count: 0) == .notSteady)
        #expect(attempt(&e, from: 8, speed: 0, { _ in Vector3(x: 1, y: 0, z: 0) }) == .notSteady)
        e.add(location: fix(10.5, kmh: 10))
        #expect(attempt(&e, from: 10, speed: nil, { _ in upright }) == .moving)
        #expect(e.config.levels.isEmpty)
        #expect(e.readings(at: at(11)).level == .notSet)
        // Fix is stale by then; road vibration under 2 degrees is accepted.
        #expect(attempt(&e, from: 15, speed: 3, { i in screen(roll: i % 2 == 0 ? 1.5 : -1.5) }) == .saved)

        e.beginLevel(at: at(20))
        feed(&e, upright, from: 20, seconds: 0.8)
        e.setOrientation(.landscapeLeft)
        #expect(e.finishLevel(at: at(21), vehicleSpeedKmh: 0) == .notSteady)
    }

    @Test func phoneMoved() {
        let config = OffRoadConfig(
            levels: ["portrait": StoredLevel(gravity: upright, date: t0)], warning: TiltWarning(enabled: true)
        )
        var e = OffRoadEngine(config: config)
        feed(&e, device(screen(roll: 70)), from: 0, seconds: 3)
        let r = e.readings(at: at(3))
        #expect(r.level == .phoneMoved && r.attitude == nil && !r.rollWarning && r.max == TiltMax())
        feed(&e, device(screen(roll: 50)), from: 3, seconds: 3)
        #expect(e.readings(at: at(6)).level == .set(t0))
        #expect(e.readings(at: at(6)).rollWarning)
    }

    // MARK: Max and warning

    @Test func maxResetUndo() {
        var e = OffRoadEngine(config: OffRoadConfig())
        // The first second after a start is not counted.
        e.add(gravity: screen(roll: 40), at: at(-5))
        feed(&e, screen(roll: 20, pitch: 10), from: 0, seconds: 3)
        feed(&e, screen(roll: -12, pitch: -8), from: 3.01, seconds: 5)
        let m = e.readings(at: at(8)).max
        #expect(abs(m.right - 20) < 0.1 && abs(m.left - 12) < 0.1 && abs(m.up - 10) < 0.1 && abs(m.down - 8) < 0.1)
        let old = e.resetMax()
        #expect(old == m)
        #expect(e.readings(at: at(8)).max == TiltMax())
        feed(&e, screen(roll: -25), from: 8.02, seconds: 4)
        e.restoreMax(old)
        let back = e.readings(at: at(12)).max
        #expect(back.right == m.right && back.left > 24)

        e.beginLevel(at: at(12.1))
        feed(&e, screen(roll: 45), from: 12.1, seconds: 1)
        #expect(e.readings(at: at(13.1)).max == back)
    }

    @Test func warningOffByDefaultAndHysteresis() {
        var e = OffRoadEngine(config: OffRoadConfig())
        #expect(e.config.warning == TiltWarning(enabled: false, roll: 25, pitch: 25))
        var t = 0.0
        func hold(_ roll: Double) -> Bool {
            feed(&e, screen(roll: roll), from: t, seconds: 6)
            t += 6.01
            return e.readings(at: at(t)).rollWarning
        }
        #expect(!hold(40))
        #expect(!hold(0))
        e.config.warning.enabled = true
        #expect(!hold(24.5))
        #expect(hold(-25.5))
        #expect(!e.readings(at: at(t)).pitchWarning)
        #expect(hold(-23.5))
        #expect(!hold(-22.5))
        #expect(!hold(24))
        #expect(TiltWarning(roll: 90, pitch: 1) == TiltWarning(roll: 45, pitch: 5))
    }

    @Test func staleMotionIsNil() {
        var e = OffRoadEngine(config: OffRoadConfig())
        #expect(e.readings(at: t0) == PhoneReadings())
        feed(&e, upright, from: 0, seconds: 1)
        #expect(e.readings(at: at(1.9)).attitude != nil)
        #expect(e.readings(at: at(2.1)).attitude == nil)
    }

    @Test func configRoundTrip() throws {
        let c = OffRoadConfig(
            levels: ["portrait": StoredLevel(gravity: upright, date: t0)], warning: TiltWarning(enabled: true, roll: 30, pitch: 15)
        )
        #expect(try JSONDecoder().decode(OffRoadConfig.self, from: JSONEncoder().encode(c)) == c)
    }

    // MARK: Heading, speed, altitude

    @Test func headingSource() {
        var h = OffRoadHeading()
        let compass = PhoneCompass(date: t0, trueHeading: 200, accuracy: 10)
        func source(_ kmh: Double) -> HeadingResult.Source? {
            h.resolve(location: fix(kmh: kmh), compass: compass, now: t0)?.source
        }
        #expect(source(7.5) == .compass)
        #expect(source(8.1) == .gps)
        #expect(source(5.5) == .gps)
        #expect(source(4.5) == .compass)
        #expect(source(7.5) == .compass)
        #expect(source(20) == .gps)
        #expect(h.resolve(location: fix(kmh: 20, course: -1), compass: compass, now: t0)?.degrees == 200)
        #expect(h.resolve(location: fix(kmh: 20, courseAccuracy: 21), compass: compass, now: t0)?.source == .compass)
        #expect(h.resolve(location: fix(kmh: 20, courseAccuracy: -1), compass: compass, now: t0)?.source == .compass)
        #expect(h.resolve(location: fix(-4, kmh: 20), compass: compass, now: t0)?.source == .compass)
        #expect(h.resolve(location: fix(kmh: 0), compass: nil, now: t0) == nil)
        #expect(h.resolve(location: nil, compass: PhoneCompass(date: t0, trueHeading: -1, accuracy: 5), now: t0) == nil)
        #expect(h.resolve(location: nil, compass: PhoneCompass(date: t0, trueHeading: 10, accuracy: -1), now: t0) == nil)
        #expect(h.resolve(location: nil, compass: PhoneCompass(date: t0, trueHeading: 360, accuracy: 25), now: t0)
            == HeadingResult(degrees: 0, source: .compass, isInaccurate: true))
    }

    @Test func engineKeepsHeadingHysteresis() {
        var e = OffRoadEngine(config: OffRoadConfig())
        e.add(location: fix(0, kmh: 9))
        e.add(location: fix(1, kmh: 6))
        #expect(e.readings(at: at(1)).heading?.source == .gps)
        #expect(e.readings(at: at(5)).heading == nil)
    }

    @Test func cardinals() {
        let expected: [(Double, String)] = [
            (0, "N"), (22, "N"), (23, "NE"), (90, "E"), (135, "SE"), (180, "S"), (245, "SW"), (270, "W"),
            (315, "NW"), (338, "N"), (359.9, "N"), (360, "N"), (-90, "W"),
        ]
        for (d, name) in expected { #expect(OffRoadHeading.cardinal(d) == name) }
        #expect(OffRoadHeading.wholeDegrees(359.7) == 0)
        #expect(OffRoadHeading.wholeDegrees(359.2) == 359)
    }

    @Test func speedAndAltitudeValidity() {
        func read(_ l: PhoneLocation, _ t: Double = 0) -> PhoneReadings {
            var e = OffRoadEngine(config: OffRoadConfig())
            e.add(location: l)
            return e.readings(at: at(t))
        }
        #expect(abs((read(fix(kmh: 36)).gpsSpeedKmh ?? 0) - 36) < 1e-9)
        #expect(read(fix(kmh: 0)).gpsSpeedKmh == 0)
        #expect(read(fix(kmh: -3.6)).gpsSpeedKmh == nil)
        #expect(read(fix(speedAccuracy: -1)).gpsSpeedKmh == nil)
        #expect(read(fix(kmh: 36), 3.5).gpsSpeedKmh == nil)
        #expect(read(fix(), 9).altitudeMeters == 100)
        #expect(read(fix(), 11).altitudeMeters == nil)
        #expect(read(fix(vertical: 0)).altitudeMeters == nil)
        #expect(read(fix(vertical: -1)).altitudeMeters == nil)
        #expect(read(fix(vertical: 51)).altitudeMeters == nil)
    }

    // MARK: Demo

    @Test(arguments: MountOrientation.allCases)
    func demo(_ o: MountOrientation) throws {
        for i in 0...1_200 {
            let t = Double(i) / 10
            let g = OffRoadDemo.gravity(at: t, orientation: o)
            let a = try #require(OffRoadAttitude.attitude(gravity: OffRoadAttitude.screenVector(g, o), level: upright))
            let want = OffRoadDemo.attitude(at: t)
            #expect(abs(a.rollDegrees - want.rollDegrees) < 0.01 && abs(a.pitchDegrees - want.pitchDegrees) < 0.01)
            #expect(abs(a.rollDegrees) <= 20 && abs(a.pitchDegrees) <= 16)
        }
        #expect(OffRoadDemo.gravity(at: 5) == OffRoadDemo.gravity(at: 65))
        #expect(OffRoadDemo.location(at: at(5), start: t0).speedMps == 0)
        #expect(OffRoadDemo.location(at: at(30), start: t0).speedMps > 3)
    }
}

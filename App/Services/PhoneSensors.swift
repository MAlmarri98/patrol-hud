// PhoneSensors.swift. Phone tilt, heading, altitude and GPS speed for the off-road screen and page-2 widgets.
// Hardware runs only while something on screen needs it and the app is in the foreground.
import UIKit
import CoreLocation
import CoreMotion
import Observation
import VehicleState

@MainActor @Observable final class PhoneSensors: NSObject {
    enum Consumer: Hashable, Sendable { case offRoad, widgets }

    struct Needs: OptionSet, Sendable {
        let rawValue: Int
        static let motion = Needs(rawValue: 1)
        static let location = Needs(rawValue: 2)
        /// True heading also needs location, which is switched on with it.
        static let compass = Needs(rawValue: 4)
    }

    private static let configKey = "offRoad.config"

    private(set) var readings = PhoneReadings()
    private(set) var isMotionAvailable = true
    private(set) var isLocationDenied = false

    /// Simulated values through the same engine, no hardware. Demo levels are never saved.
    var isDemo = false {
        didSet {
            guard isDemo != oldValue else { return }
            loadEngine()
            apply()
        }
    }

    /// Saved when changed.
    var warning = TiltWarning() {
        didSet {
            guard warning != engine.config.warning else { return }
            engine.config.warning = warning
            save()
            publish()
        }
    }

    // Created on first use: SwiftUI may build this object many times without showing it.
    @ObservationIgnored private var motion: CMMotionManager?
    @ObservationIgnored private var location: CLLocationManager?
    @ObservationIgnored private var engine = OffRoadEngine(config: OffRoadConfig())
    @ObservationIgnored private var orientation = MountOrientation.portrait
    @ObservationIgnored private var consumers: [Consumer: Needs] = [:]
    @ObservationIgnored private var running: Needs = []
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var demoStart = Date.now
    @ObservationIgnored private var isBackground = false
    @ObservationIgnored private var observesApp = false

    // MARK: Consumers

    func start(_ c: Consumer, needs: Needs) {
        observeApp()
        // Another instance may have saved a new level or warning since.
        if consumers.isEmpty { loadConfig() }
        consumers[c] = needs
        apply()
    }

    func stop(_ c: Consumer) {
        guard consumers.removeValue(forKey: c) != nil else { return }
        apply()
    }

    func setOrientation(_ o: UIInterfaceOrientation) {
        let new: MountOrientation = switch o {
        case .landscapeLeft: .landscapeLeft
        case .landscapeRight: .landscapeRight
        default: .portrait
        }
        guard new != orientation else { return }
        orientation = new
        engine.setOrientation(new)
        location?.headingOrientation = headingOrientation
        publish()
    }

    // MARK: Level, max

    /// Averages for about 1 s. Nothing is saved unless the result is `.saved`.
    func setLevel(vehicleSpeedKmh: Double?) async -> LevelResult {
        engine.beginLevel(at: .now)
        publish()
        try? await Task.sleep(for: .seconds(1))
        // The demo car's speed is unrelated to the simulated track; its GPS speed still counts.
        let result = engine.finishLevel(at: .now, vehicleSpeedKmh: isDemo ? nil : vehicleSpeedKmh)
        if result == .saved { save() }
        publish()
        return result
    }

    func resetLevel() {
        engine.resetLevel()
        save()
        publish()
    }

    func resetMax() -> TiltMax {
        defer { publish() }
        return engine.resetMax()
    }

    func restoreMax(_ old: TiltMax) {
        engine.restoreMax(old)
        publish()
    }

    // MARK: Hardware

    private func apply() {
        var needs = isBackground ? [] : consumers.values.reduce(into: Needs()) { $0.formUnion($1) }
        if needs.contains(.compass) { needs.insert(.location) }

        if needs.isEmpty {
            ticker?.cancel()
            ticker = nil
        } else if ticker == nil {
            ticker = Task { [weak self] in
                while !Task.isCancelled {
                    guard self != nil else { return }
                    self?.tick()
                    try? await Task.sleep(for: .milliseconds(67))
                }
            }
        }

        let hardware: Needs = isDemo ? [] : needs
        setMotion(on: hardware.contains(.motion))
        running = hardware
        updateLocation()
        if isDemo {
            isMotionAvailable = true
            isLocationDenied = false
        }
        if needs.isEmpty { clearReadings() } else { publish() }
    }

    /// Nothing is measured while stopped: drop the last values so they are not shown or graphed as fresh.
    private func clearReadings() {
        readings.attitude = nil
        readings.heading = nil
        readings.altitudeMeters = nil
        readings.gpsSpeedKmh = nil
        readings.rollWarning = false
        readings.pitchWarning = false
    }

    private func setMotion(on: Bool) {
        guard on else {
            motion?.stopDeviceMotionUpdates()
            return
        }
        let m = motion ?? CMMotionManager()
        motion = m
        isMotionAvailable = m.isDeviceMotionAvailable
        guard m.isDeviceMotionAvailable, !m.isDeviceMotionActive else { return }
        m.deviceMotionUpdateInterval = 1.0 / 30
        m.startDeviceMotionUpdates(to: .main) { @Sendable [weak self] data, _ in
            guard let self, let data else { return }
            let gravity = Vector3(x: data.gravity.x, y: data.gravity.y, z: data.gravity.z)
            // Sample time is seconds since boot.
            let date = Date.now.addingTimeInterval(data.timestamp - ProcessInfo.processInfo.systemUptime)
            MainActor.assumeIsolated { self.received(gravity, at: date) }
        }
    }

    private func updateLocation() {
        guard running.contains(.location) else {
            location?.stopUpdatingLocation()
            location?.stopUpdatingHeading()
            return
        }
        let m = location ?? makeLocationManager()
        location = m
        m.headingOrientation = headingOrientation
        if m.authorizationStatus == .notDetermined { m.requestWhenInUseAuthorization() }
        authorizationChanged(m.authorizationStatus)
    }

    private func makeLocationManager() -> CLLocationManager {
        let m = CLLocationManager()
        m.delegate = self
        m.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        m.distanceFilter = kCLDistanceFilterNone
        m.activityType = .automotiveNavigation
        m.pausesLocationUpdatesAutomatically = false
        return m
    }

    private func authorizationChanged(_ status: CLAuthorizationStatus) {
        guard running.contains(.location) else { return }
        isLocationDenied = status == .denied || status == .restricted
        guard status == .authorizedWhenInUse || status == .authorizedAlways else { return }
        location?.startUpdatingLocation()
        if running.contains(.compass), CLLocationManager.headingAvailable() { location?.startUpdatingHeading() }
    }

    /// Device orientation names are the mirror of the interface ones.
    private var headingOrientation: CLDeviceOrientation {
        switch orientation {
        case .portrait: .portrait
        case .landscapeLeft: .landscapeRight
        case .landscapeRight: .landscapeLeft
        }
    }

    // MARK: Data

    private func received(_ gravity: Vector3, at date: Date) {
        guard running.contains(.motion) else { return }
        engine.add(gravity: gravity, at: date)
    }

    private func received(_ fixes: [PhoneLocation]) {
        guard running.contains(.location) else { return }
        for fix in fixes { engine.add(location: fix) }
    }

    private func received(_ compass: PhoneCompass) {
        guard running.contains(.compass) else { return }
        engine.add(compass: compass)
    }

    private func tick() {
        if isDemo {
            let now = Date.now
            // Two samples per tick keep the 30 Hz that Set level expects.
            for date in [now.addingTimeInterval(-0.033), now] {
                engine.add(gravity: OffRoadDemo.gravity(at: date.timeIntervalSince(demoStart), orientation: orientation),
                           at: date)
            }
            engine.add(location: OffRoadDemo.location(at: now, start: demoStart))
            engine.add(compass: OffRoadDemo.compass(at: now, start: demoStart))
        }
        publish()
    }

    private func publish() {
        var new = engine.readings(at: .now)
        new.isSimulated = isDemo
        if new != readings { readings = new }
    }

    // MARK: Config

    private func loadEngine() {
        engine = OffRoadEngine(config: OffRoadConfig())
        engine.setOrientation(orientation)
        demoStart = .now
        loadConfig()
        publish()
    }

    private func loadConfig() {
        var config = Self.storedConfig()
        if isDemo { config.levels = engine.config.levels }
        engine.config = config
        warning = config.warning
    }

    private func save() {
        var config = engine.config
        if isDemo { config.levels = Self.storedConfig().levels }
        guard let data = try? JSONEncoder().encode(config) else { return }
        UserDefaults.standard.set(data, forKey: Self.configKey)
    }

    private static func storedConfig() -> OffRoadConfig {
        UserDefaults.standard.data(forKey: configKey)
            .flatMap { try? JSONDecoder().decode(OffRoadConfig.self, from: $0) } ?? OffRoadConfig()
    }

    // MARK: Background

    private func observeApp() {
        isBackground = UIApplication.shared.applicationState == .background
        guard !observesApp else { return }
        observesApp = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(enteredBackground),
                           name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(willEnterForeground),
                           name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @objc private func enteredBackground() {
        isBackground = true
        apply()
    }

    @objc private func willEnterForeground() {
        isBackground = false
        apply()
    }
}

extension PhoneSensors: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.authorizationChanged(status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fixes = locations.map {
            PhoneLocation(date: $0.timestamp, speedMps: $0.speed, speedAccuracy: $0.speedAccuracy,
                          courseDegrees: $0.course, courseAccuracy: $0.courseAccuracy,
                          altitudeMeters: $0.altitude, verticalAccuracy: $0.verticalAccuracy)
        }
        Task { @MainActor in self.received(fixes) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let compass = PhoneCompass(date: newHeading.timestamp, trueHeading: newHeading.trueHeading,
                                   accuracy: newHeading.headingAccuracy)
        Task { @MainActor in self.received(compass) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // No fix: the values go stale and show "--".
    }
}

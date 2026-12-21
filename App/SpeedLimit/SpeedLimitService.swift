// SpeedLimitService.swift. Looks up the posted speed limit of the current road (OpenStreetMap via Overpass)
// and debounces the "over the limit" flag. Active only while a live session runs, the dashboard is on screen
// and the setting is on. No background location, no personal data sent (only a bounding box).
import Foundation
import CoreLocation
import Observation
import VehicleState

@MainActor @Observable final class SpeedLimitService: NSObject {
    /// Posted limit of the current road in km/h, nil when unknown, disabled, denied or offline.
    private(set) var limitKmh: Double?
    private(set) var gpsSpeedKmh: Double?
    private(set) var courseDegrees: Double?
    /// True once the debounced alert says the speed is over limit + tolerance.
    private(set) var isOver = false

    // MARK: Inputs (set by AppModel / dashboard)
    @ObservationIgnored private var sessionRunning = false
    @ObservationIgnored private var dashboardVisible = false
    @ObservationIgnored private var enabled = true
    @ObservationIgnored private var toleranceKmh = 5
    @ObservationIgnored private var vehicleSpeedKmh: Double?

    // MARK: Internals
    @ObservationIgnored private var manager: CLLocationManager?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var lastLocation: GeoPoint?
    @ObservationIgnored private var cache = SpeedLimitAreaCache()
    @ObservationIgnored private var throttle = RequestThrottle()
    @ObservationIgnored private var alert = SpeedLimitAlert(requiredConsecutive: 3)
    @ObservationIgnored private var fetchTask: Task<Void, Never>?
    @ObservationIgnored private var askedForAuthorization = false

    private static let endpoint = URL(string: "https://overpass-api.de/api/interpreter")!
    private static let areaRadiusMeters = 500.0

    // MARK: Activation

    /// Called from the dashboard and when session state or settings change.
    func setContext(sessionRunning: Bool, dashboardVisible: Bool, enabled: Bool, toleranceKmh: Int) {
        self.sessionRunning = sessionRunning
        self.dashboardVisible = dashboardVisible
        self.enabled = enabled
        self.toleranceKmh = toleranceKmh
        if enabled && sessionRunning && dashboardVisible { start() } else { stop() }
        evaluate()
    }

    /// Latest vehicle (OBD / Consult) speed, nil when not fresh. Called on every published snapshot.
    func updateVehicleSpeed(_ kmh: Double?, enabled: Bool, toleranceKmh: Int) {
        vehicleSpeedKmh = kmh
        self.enabled = enabled
        self.toleranceKmh = toleranceKmh
        evaluate()
    }

    func start() {
        guard !running else { return }
        let m = manager ?? {
            let new = CLLocationManager()
            new.delegate = self
            new.desiredAccuracy = kCLLocationAccuracyBest
            new.distanceFilter = 10
            new.activityType = .automotiveNavigation
            new.pausesLocationUpdatesAutomatically = false
            manager = new
            return new
        }()
        switch m.authorizationStatus {
        case .notDetermined:
            if !askedForAuthorization {
                askedForAuthorization = true
                m.requestWhenInUseAuthorization()
            }
            running = true
        case .authorizedWhenInUse, .authorizedAlways:
            running = true
            m.startUpdatingLocation()
        default:
            // Denied or restricted: stay quiet, limit stays nil.
            running = false
        }
    }

    func stop() {
        manager?.stopUpdatingLocation()
        running = false
        fetchTask?.cancel()
        fetchTask = nil
        lastLocation = nil
        gpsSpeedKmh = nil
        courseDegrees = nil
        if limitKmh != nil { limitKmh = nil }
    }

    // MARK: Location handling

    fileprivate func authorizationChanged(_ status: CLAuthorizationStatus) {
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            if running { manager?.startUpdatingLocation() } else if enabled && sessionRunning && dashboardVisible { start() }
        default:
            manager?.stopUpdatingLocation()
            limitKmh = nil
            evaluate()
        }
    }

    fileprivate func received(lat: Double, lon: Double, speedMps: Double, course: Double) {
        guard running else { return }
        let point = GeoPoint(lat: lat, lon: lon)
        lastLocation = point
        gpsSpeedKmh = speedMps >= 0 ? speedMps * 3.6 : nil
        courseDegrees = course >= 0 ? course : nil
        if cache.covers(point, marginMeters: 100) {
            recompute()
        } else {
            fetchIfAllowed(around: point)
        }
        evaluate()
    }

    private func recompute() {
        guard let p = lastLocation else { limitKmh = nil; return }
        limitKmh = SpeedLimitResolver.limit(ways: cache.ways, at: p, courseDegrees: courseDegrees, maxDistanceMeters: 30)
    }

    private func evaluate() {
        let speed = vehicleSpeedKmh ?? gpsSpeedKmh
        let active = enabled && running
        _ = alert.update(speedKmh: speed, limitKmh: active ? limitKmh : nil, toleranceKmh: toleranceKmh, enabled: active)
        if isOver != alert.isOver { isOver = alert.isOver }
    }

    // MARK: Overpass

    private func fetchIfAllowed(around point: GeoPoint) {
        guard fetchTask == nil, throttle.canRequest(now: .now) else { return }
        let box = OverpassCodec.bbox(around: point, radiusMeters: Self.areaRadiusMeters)
        let body = OverpassCodec.queryBody(minLat: box.minLat, minLon: box.minLon, maxLat: box.maxLat, maxLon: box.maxLon)
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("PatrolHUD/1.0", forHTTPHeaderField: "User-Agent")
        request.httpBody = Data(body.utf8)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.httpCookieStorage = nil
        let session = URLSession(configuration: config)
        fetchTask = Task { [weak self] in
            var ways: [SpeedLimitWay]?
            do {
                let (data, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                    ways = OverpassCodec.parseWays(data)
                }
            } catch {
                ways = nil
            }
            session.finishTasksAndInvalidate()
            guard !Task.isCancelled else { return }
            self?.fetchFinished(ways: ways, box: box)
        }
    }

    private func fetchFinished(ways: [SpeedLimitWay]?, box: (minLat: Double, minLon: Double, maxLat: Double, maxLon: Double)) {
        fetchTask = nil
        if let ways {
            throttle.recordSuccess(now: .now)
            cache.store(ways: ways, bbox: box)
            recompute()
        } else {
            throttle.recordFailure(now: .now)
            limitKmh = nil
        }
        evaluate()
    }
}

extension SpeedLimitService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.authorizationChanged(status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last, loc.horizontalAccuracy >= 0 else { return }
        let lat = loc.coordinate.latitude, lon = loc.coordinate.longitude
        let speed = loc.speed, course = loc.course
        Task { @MainActor in self.received(lat: lat, lon: lon, speedMps: speed, course: course) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // Transient failures (no fix) are ignored; the limit simply stays as is or nil.
    }
}

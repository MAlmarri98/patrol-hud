// SpeedLimitService.swift. Looks up the posted speed limit of the current road (OpenStreetMap via Overpass)
// and debounces the "over the limit" flag. Active only while a live session runs, the dashboard is on screen
// and the setting is on. No background location, no personal data sent (only a bounding box).
import Foundation
import CoreLocation
import Observation
import VehicleState

/// One GPS speed as reported by the receiver, for the smoothed speed readout.
struct GPSSpeedFix: Sendable, Equatable {
    var kmh: Double
    /// m/s; negative when the receiver cannot tell.
    var speedAccuracy: Double
    var date: Date
}

@MainActor @Observable final class SpeedLimitService: NSObject {
    /// Posted limit of the current road in km/h, nil when unknown, disabled, denied or offline.
    private(set) var limitKmh: Double?
    /// True when the limit comes from the nearest main road beyond the exact-match distance.
    private(set) var limitIsApproximate = false
    @ObservationIgnored private var limitResult: SpeedLimitResult?
    @ObservationIgnored private var ignoredRoad: SpeedLimitIgnoredRoad?
    private(set) var gpsSpeedKmh: Double?
    private(set) var courseDegrees: Double?
    /// True once the debounced alert says the speed is over limit + tolerance.
    private(set) var isOver = false
    /// Live diagnostics snapshot (shown on the Diagnostics screen).
    private(set) var status = SpeedLimitStatus()

    // MARK: Inputs (set by AppModel / dashboard)
    @ObservationIgnored private var sessionRunning = false
    @ObservationIgnored private var dashboardVisible = false
    @ObservationIgnored private var enabled = true
    @ObservationIgnored private var toleranceKmh = 5
    @ObservationIgnored private var vehicleSpeedKmh: Double?
    @ObservationIgnored private var diagnosticsVisible = false
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var fixAccuracy: Double?
    @ObservationIgnored private var fixDate: Date?
    /// Latest GPS speed; nil when stopped, invalid or in demo. Not observed: the speed readout reads it every frame.
    @ObservationIgnored private(set) var gpsFix: GPSSpeedFix?
    @ObservationIgnored private var requestDate: Date?
    @ObservationIgnored private var requestOutcome: OverpassOutcome?
    @ObservationIgnored private var cachedAreaMeters: Double?
    @ObservationIgnored private var dataSource: SpeedLimitDataSource?
    @ObservationIgnored private var serverErrors: [OverpassServerError] = []
    @ObservationIgnored private var retryAfter: Date?
    @ObservationIgnored private var nearest: SpeedLimitNearestRoad?
    @ObservationIgnored private var permission: SpeedLimitPermission = .notAsked

    // MARK: Internals
    @ObservationIgnored private var manager: CLLocationManager?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var lastLocation: GeoPoint?
    @ObservationIgnored private var cache = SpeedLimitAreaCache()
    @ObservationIgnored private let lookup = SpeedLimitService.makeLookup()
    @ObservationIgnored private var alert = SpeedLimitAlert(requiredConsecutive: 3)
    @ObservationIgnored private var fetchTask: Task<Void, Never>?
    @ObservationIgnored private var askedForAuthorization = false

    private static let areaRadiusMeters = 500.0

    // MARK: Activation

    /// Called from the dashboard and when session state or settings change.
    func setContext(sessionRunning: Bool, dashboardVisible: Bool, enabled: Bool, toleranceKmh: Int, isDemo: Bool = false) {
        self.dashboardVisible = dashboardVisible
        applyContext(sessionRunning: sessionRunning, enabled: enabled, toleranceKmh: toleranceKmh, isDemo: isDemo)
    }

    /// Diagnostics screen on screen (and app active) also keeps the lookup running.
    func setDiagnosticsVisible(_ visible: Bool, sessionRunning: Bool, enabled: Bool, toleranceKmh: Int, isDemo: Bool) {
        diagnosticsVisible = visible
        applyContext(sessionRunning: sessionRunning, enabled: enabled, toleranceKmh: toleranceKmh, isDemo: isDemo)
    }

    private func applyContext(sessionRunning: Bool, enabled: Bool, toleranceKmh: Int, isDemo: Bool) {
        self.sessionRunning = sessionRunning
        self.enabled = enabled
        self.toleranceKmh = toleranceKmh
        self.isDemo = isDemo
        if enabled && sessionRunning && (dashboardVisible || diagnosticsVisible) { start() } else { stop() }
        updatePermission()
        evaluate()
    }

    private func updatePermission() {
        let st = (manager ?? CLLocationManager()).authorizationStatus
        switch st {
        case .notDetermined: permission = .notAsked
        case .authorizedWhenInUse: permission = .whenInUse
        case .authorizedAlways: permission = .always
        default: permission = .denied
        }
    }

    private func refreshStatus() {
        var n = SpeedLimitStatus()
        n.enabled = enabled
        n.toleranceKmh = toleranceKmh
        n.isDemo = isDemo
        n.permission = permission
        n.lookupActive = running && enabled
        if !n.lookupActive {
            if !enabled { n.inactiveReason = .settingOff }
            else if !sessionRunning { n.inactiveReason = .noSession }
            else if !(dashboardVisible || diagnosticsVisible) { n.inactiveReason = .notVisible }
            else if permission == .denied { n.inactiveReason = .locationDenied }
        }
        n.fixAccuracyMeters = fixAccuracy
        n.fixDate = fixDate
        n.courseDegrees = courseDegrees
        n.requestDate = requestDate
        n.requestOutcome = requestOutcome
        n.requestInFlight = fetchTask != nil
        n.nextRetryDate = retryAfter
        n.dataSource = dataSource
        n.serverErrors = serverErrors
        n.cachedAreaMeters = cachedAreaMeters
        n.nearest = nearest
        n.limitKmh = limitKmh
        n.limitIsApproximate = limitIsApproximate
        n.limitWayName = limitResult?.wayName
        n.ignoredRoad = ignoredRoad
        n.limitDistanceMeters = limitResult?.distanceMeters
        n.speedKmh = vehicleSpeedKmh ?? gpsSpeedKmh
        n.speedSource = vehicleSpeedKmh != nil ? "vehicle" : (gpsSpeedKmh != nil ? "GPS" : nil)
        n.isOver = isOver
        if n != status { status = n }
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
        fixDate = nil
        gpsFix = nil
        fixAccuracy = nil
        nearest = nil
        setResult(nil)
    }

    // MARK: Location handling

    fileprivate func authorizationChanged(_ status: CLAuthorizationStatus) {
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            updatePermission()
            if running { manager?.startUpdatingLocation() } else if enabled && sessionRunning && (dashboardVisible || diagnosticsVisible) { start() }
        default:
            manager?.stopUpdatingLocation()
            setResult(nil)
            updatePermission()
            evaluate()
        }
    }

    fileprivate func received(lat: Double, lon: Double, speedMps: Double, speedAccuracy: Double, course: Double, accuracy: Double, date: Date) {
        guard running else { return }
        fixAccuracy = accuracy
        fixDate = date
        let point = GeoPoint(lat: lat, lon: lon)
        lastLocation = point
        gpsSpeedKmh = speedMps >= 0 ? speedMps * 3.6 : nil
        gpsFix = speedMps >= 0 && !isDemo ? GPSSpeedFix(kmh: speedMps * 3.6, speedAccuracy: speedAccuracy, date: date) : nil
        courseDegrees = course >= 0 ? course : nil
        if cache.covers(point, marginMeters: SpeedLimitResolver.areaCacheMarginMeters) {
            recompute()
        } else {
            fetchIfAllowed(around: point)
        }
        evaluate()
    }

    private func recompute() {
        guard let p = lastLocation else { setResult(nil); nearest = nil; return }
        if let n = SpeedLimitResolver.nearest(ways: cache.ways, at: p) {
            nearest = SpeedLimitNearestRoad(name: n.way.name, highway: n.way.highway, distanceMeters: n.distanceMeters,
                                            rawMaxspeed: n.way.rawMaxspeed, withinMatchDistance: n.distanceMeters <= 30)
        } else {
            nearest = nil
        }
        let res = SpeedLimitResolver.resolution(ways: cache.ways, at: p, courseDegrees: courseDegrees)
        setResult(res.result)
        ignoredRoad = res.ignored
    }

    private func setResult(_ r: SpeedLimitResult?) {
        limitResult = r
        ignoredRoad = nil
        if limitKmh != r?.limitKmh { limitKmh = r?.limitKmh }
        let approx = r?.isApproximate ?? false
        if limitIsApproximate != approx { limitIsApproximate = approx }
    }

    private func evaluate() {
        let speed = vehicleSpeedKmh ?? gpsSpeedKmh
        let active = enabled && running
        _ = alert.update(speedKmh: speed, limitKmh: active ? limitKmh : nil, toleranceKmh: toleranceKmh, enabled: active)
        if isOver != alert.isOver { isOver = alert.isOver }
        refreshStatus()
    }

    // MARK: Overpass

    /// Built-in UAE data first, then the disk cache (Application Support), then Overpass with server failover. Each request has an 8 s
    /// timeout; only a bounding box is sent, with the generic User-Agent "PatrolHUD/1.0".
    private static func makeLookup() -> RoadLookup {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 8
        config.httpCookieStorage = nil
        let session = URLSession(configuration: config)
        let client = OverpassClient { server, body in
            var request = URLRequest(url: server, timeoutInterval: 8)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.setValue("PatrolHUD/1.0", forHTTPHeaderField: "User-Agent")
            request.httpBody = body
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw OverpassFetchError.failed("no HTTP response") }
                return (data, http.statusCode)
            } catch let error as URLError {
                switch error.code {
                case .timedOut: throw OverpassFetchError.timeout
                case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                    throw OverpassFetchError.offline
                default: throw OverpassFetchError.failed("URLError \(error.code.rawValue)")
                }
            }
        }
        var dir: URL?
        if let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            dir = base.appendingPathComponent("SpeedLimitRoads", isDirectory: true)
        }
        // Built-in UAE data (OpenStreetMap, ODbL): memory-mapped, tiles are decoded on demand.
        let bundled = Bundle.main.url(forResource: "uae-speedlimits", withExtension: "bin")
            .flatMap { BundledSpeedLimitData(url: $0) }
        return RoadLookup(client: client, cache: dir.map { RoadTileCache(directory: $0) }, bundled: bundled)
    }

    private func fetchIfAllowed(around point: GeoPoint) {
        guard fetchTask == nil, Date.now >= (retryAfter ?? .distantPast) else { return }
        let lookup = self.lookup
        fetchTask = Task { [weak self] in
            let result = await lookup.load(around: point, radiusMeters: Self.areaRadiusMeters)
            guard !Task.isCancelled else { return }
            self?.fetchFinished(result)
        }
    }

    private func fetchFinished(_ result: RoadLookupResult) {
        fetchTask = nil
        serverErrors = result.errors
        retryAfter = result.nextRetry
        switch result.kind {
        case .roads(let ways, let box, let source):
            dataSource = source
            if case .network = source {
                requestDate = .now
                requestOutcome = .ok(roads: ways.count)
            }
            cachedAreaMeters = (box.maxLat - box.minLat) * 111_320.0
            cache.store(ways: ways, bbox: box)
            recompute()
        case .failed(let outcome):
            requestDate = .now
            requestOutcome = outcome
            setResult(nil)
        case .throttled:
            break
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
        let speed = loc.speed, speedAccuracy = loc.speedAccuracy, course = loc.course
        let acc = loc.horizontalAccuracy, date = loc.timestamp
        Task { @MainActor in self.received(lat: lat, lon: lon, speedMps: speed, speedAccuracy: speedAccuracy, course: course, accuracy: acc, date: date) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // Transient failures (no fix) are ignored; the limit simply stays as is or nil.
    }
}

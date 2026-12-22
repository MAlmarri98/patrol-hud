// AccelerationGPS.swift. Phone GPS speed for the acceleration test, on only while a test is active.
// Separate from SpeedLimitService, whose updates are thinned to one per 10 m and tied to the dashboard.
import Foundation
import CoreLocation
import VehicleState

@MainActor final class AccelerationGPS: NSObject {
    private var manager: CLLocationManager?
    private var onPoint: ((AccelerationPoint) -> Void)?

    /// Delivers only fixes that pass the accuracy gate. Without permission nothing arrives and the car speed is used.
    func start(_ onPoint: @escaping (AccelerationPoint) -> Void) {
        self.onPoint = onPoint
        let m = manager ?? {
            let new = CLLocationManager()
            new.delegate = self
            new.desiredAccuracy = kCLLocationAccuracyBestForNavigation
            new.distanceFilter = kCLDistanceFilterNone
            new.activityType = .automotiveNavigation
            new.pausesLocationUpdatesAutomatically = false
            manager = new
            return new
        }()
        if m.authorizationStatus == .notDetermined { m.requestWhenInUseAuthorization() }
        authorizationChanged(m.authorizationStatus)
    }

    func stop() {
        onPoint = nil
        manager?.stopUpdatingLocation()
    }

    private func authorizationChanged(_ status: CLAuthorizationStatus) {
        guard onPoint != nil, status == .authorizedWhenInUse || status == .authorizedAlways else { return }
        manager?.startUpdatingLocation()
    }

    private func received(_ points: [AccelerationPoint]) {
        for point in points { onPoint?(point) }
    }
}

extension AccelerationGPS: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.authorizationChanged(status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let points = locations
            .filter {
                AccelerationTest.gpsIsGood(speed: $0.speed, horizontalAccuracy: $0.horizontalAccuracy,
                                           speedAccuracy: $0.speedAccuracy)
            }
            .map { AccelerationPoint(time: $0.timestamp, kmh: $0.speed * 3.6, source: .gps) }
        guard !points.isEmpty else { return }
        Task { @MainActor in self.received(points) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // No fix: the car speed is used.
    }
}

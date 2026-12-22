// SpeedReadoutDriver.swift. Smoothed speed digits shared by the hero gauge and the compact header (display only).
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

/// Called from inside a `TimelineView(.animation)`, like `GaugeDriver`. One instance feeds both readouts, so they
/// always agree; repeated calls with the same sample are ignored by the smoother.
final class SpeedReadoutDriver {
    private var smoother = SpeedSmoother()
    private var latch = OverLimitLatch()
    private static let throttleKeys: [MetricKey] = [.standard(.throttle), ConsultIIMetrics.key(for: 0x120F)].compactMap { $0 }

    /// "--" unless the reading is fresh, exactly like every other readout.
    /// `snapshot` and `gps` only help the smoother decide sooner; both may be empty.
    func text(_ reading: Reading, snapshot: VehicleSnapshot, gps: GPSSpeedFix?, now: Date) -> String {
        guard reading.status == .fresh, let value = reading.value, let date = reading.date else {
            smoother.reset()
            return ReadingFormatter.string(reading, decimals: 0)
        }
        if let gps { smoother.addGPS(kmh: gps.kmh, speedAccuracy: gps.speedAccuracy, at: gps.date) }
        let rpm = snapshot.reading(.standard(.rpm))
        if rpm.status == .fresh, let v = rpm.value, let d = rpm.date { smoother.addRPM(v, at: d) }
        // Only if it is polled anyway: always on OBD-II, on Consult when a throttle tile is on the dashboard.
        for key in Self.throttleKeys {
            let throttle = snapshot.reading(key)
            guard throttle.status == .fresh, let v = throttle.value, let d = throttle.date else { continue }
            smoother.addThrottle(v, at: d)
            break
        }
        smoother.add(value, at: date)
        return ReadingFormatter.number(smoother.value(at: now) ?? value, decimals: 0) ?? ReadingFormatter.placeholder
    }

    /// Red comes from the alert on the real speed, held briefly so it cannot flicker at the threshold.
    func color(_ reading: Reading, isOver: Bool, now: Date, palette: HUDPalette) -> Color {
        let over = latch.update(isOver: isOver, now: now)
        guard reading.status == .fresh else { return palette.stale }
        return over ? palette.crit : palette.textPrimary
    }
}

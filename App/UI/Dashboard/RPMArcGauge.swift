// RPMArcGauge.swift (WP5). Segmented arc, redline from EngineProfile, peak-hold marker, speed inside.
import SwiftUI
import PIDDecoding
import VehicleState

struct RPMArcGauge: View {
    /// Largest speed numeral (88 pt portrait, 104 pt landscape).
    var maxSpeedFont: CGFloat = 88
    /// Smoothed speed digits, shared with the compact header.
    var speedDriver: SpeedReadoutDriver
    var onSelect: (MetricKey) -> Void = { _ in }

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sweepClock) private var sweepClock
    @Environment(\.hudPalette) private var palette
    @State private var driver = GaugeDriver(timeConstant: 0.25)
    @State private var peak = PeakTracker()

    var body: some View {
        let settings = model.settings
        let profile = settings.engine
        let snap = model.snapshot
        let rpm = snap.reading(.standard(.rpm))
        let speed = snap.reading(.standard(.speed))
        let level = snap.level(for: .standard(.rpm)).hudSeverity
        let spec = ArcGaugeSpec.rpm(maxRPM: profile.gaugeMaxRPM, redlineRPM: profile.redlineRPM)
        let rpmText = ReadingFormatter.string(rpm, decimals: 0)
        let speedText = ReadingFormatter.string(speed, decimals: 0)
        let liveRPM: Double? = rpm.status == .fresh ? rpm.value : nil

        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let speedFont = min(side * 0.27, maxSpeedFont)
            TimelineView(.animation) { tl in
                let sweep = sweepClock?.frame(at: tl.date, delay: 0, reduceMotion: reduceMotion)
                let target = liveRPM.map { min(max($0 / profile.gaugeMaxRPM, 0), 1) }
                let frac = driver.fraction(target: target, now: tl.date, reduceMotion: reduceMotion, sweep: sweep)
                let peakRPM = peak.update(live: liveRPM, now: tl.date, reduceMotion: reduceMotion)
                let showPeak: Double? = {
                    guard let p = peakRPM, let l = liveRPM, p - l > 50 else { return nil }
                    return min(max(p / profile.gaugeMaxRPM, 0), 1)
                }()
                let state = ArcGaugeState(
                    fraction: frac, severity: level, peakFraction: showPeak,
                    tickOpacity: sweep?.tickOpacity ?? 1,
                    criticalOutline: level == .critical ? (reduceMotion ? 1 : 0.65 + 0.35 * sin(tl.date.timeIntervalSinceReferenceDate * 2 * .pi)) : nil)
                ZStack {
                    ArcGaugeCanvas(spec: spec, state: state)
                    VStack(spacing: 0) {
                        Text(speedDriver.text(speed, snapshot: snap, gps: model.speedLimit.gpsFix, now: tl.date))
                            .font(HUDTheme.numeral(size: speedFont))
                            .foregroundStyle(speedDriver.color(speed, isOver: model.speedLimit.isOver, now: tl.date, palette: palette))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        HStack(spacing: 8) {
                            Text("km/h")
                                .font(HUDTheme.unitFont)
                                .foregroundStyle(palette.textSecondary)
                            if let limit = model.speedLimit.limitKmh {
                                SpeedLimitSignView(limitKmh: Int(limit.rounded()), size: max(side * 0.11, 28), approximate: model.speedLimit.limitIsApproximate)
                            }
                        }
                        // Fixed height so the sign appearing never shifts the speed digits.
                        .frame(height: max(side * 0.11, 28))
                        Text(rpmText == "--" ? "-- RPM" : "\(rpmText) RPM")
                            .font(HUDTheme.numeral(size: 28))
                            .foregroundStyle(rpm.status == .fresh ? palette.accent : palette.stale)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .padding(.top, 4)
                    }
                    .padding(.horizontal, side * 0.2)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Rectangle())
        .onTapGesture { onSelect(.standard(.rpm)) }
        .onLongPressGesture(minimumDuration: 0.6) { peak.reset() }
        .onChange(of: model.tripStartedAt) { peak.reset() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Engine speed and vehicle speed")
        .accessibilityValue("\(rpmText == "--" ? "RPM no data" : "\(rpmText) RPM"), \(speedText == "--" ? "speed no data" : "\(speedText) kilometres per hour")")
        .accessibilityHint("Long press to reset the peak marker")
        .accessibilityAddTraits(.isButton)
    }
}

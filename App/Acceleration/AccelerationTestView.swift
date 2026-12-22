// AccelerationTestView.swift. Acceleration test: 0-100, 100-200, 0-200 km/h, quarter mile and saved runs.
import SwiftUI
import PIDDecoding
import VehicleState

struct AccelerationTestView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette

    @State private var mutedUntil: Date?

    private var test: AccelerationTest? { model.acceleration }
    private var isActive: Bool { test?.phase.isActive == true }

    var body: some View {
        List {
            Section {
                VStack(spacing: HUDTheme.gap) {
                    status
                    results
                    button
                    Text("Closed road or track only.")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(palette.warn)
                    Text("Times are approximate. Only speed and coolant are read while the test is on; other gauges and alerts pause.")
                        .font(.footnote).foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
            }
            if !model.accelerationHistory.isEmpty {
                Section("Past runs") {
                    ForEach(model.accelerationHistory) { run in
                        row(run).listRowBackground(palette.surface)
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { model.accelerationHistory[$0].id }
                        for id in ids { model.deleteAccelerationRun(id) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .top, spacing: 0) { alertBanner }
        .background(palette.bg)
        .navigationTitle("Acceleration")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.reloadAccelerationHistory() }
        .onDisappear { model.stopAccelerationTest() }
    }

    // MARK: Alert

    /// Same banner as the dashboard. On equal levels coolant wins: it is the only alert still updating during a test.
    @ViewBuilder private var alertBanner: some View {
        let top = model.snapshot.alerts.max { a, b in
            a.level == b.level ? b.metric == .standard(.coolant) && a.metric != b.metric : a.level < b.level
        }
        if let top, top.level != .none, mutedUntil.map({ $0 < .now }) ?? true {
            AlertBanner(alert: top, info: MetricInfo.info(for: top.metric, settings: model.settings)) {
                mutedUntil = Date.now.addingTimeInterval(60)
                Task {
                    try? await Task.sleep(for: .seconds(61))
                    mutedUntil = nil
                }
            }
            .padding(.horizontal, HUDTheme.marginPortrait)
            .padding(.vertical, 6)
            .background(palette.bg)
        }
    }

    // MARK: Live

    private var status: some View {
        VStack(spacing: 4) {
            Text(headline)
                .font(.title2.weight(.bold)).foregroundStyle(headlineColor)
                .multilineTextAlignment(.center)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(isActive ? test?.speedKmh.map { String(format: "%.0f", $0) } ?? "--" : "--")
                    .font(HUDTheme.numeral(size: 96)).foregroundStyle(palette.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("km/h").font(.headline).foregroundStyle(palette.textSecondary)
            }
            elapsed
            if let test {
                Text("Speed from \(Self.name(test.source))")
                    .font(.footnote).foregroundStyle(palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var elapsed: some View {
        if let test, test.phase == .running, let start = test.startedAt {
            TimelineView(.periodic(from: .now, by: 0.1)) { context in
                Text(String(format: "%.1f s", max(0, context.date.timeIntervalSince(start))))
                    .font(HUDTheme.numeral(size: 34)).foregroundStyle(palette.accent)
            }
        }
    }

    private var headline: String {
        guard let test else {
            return model.sessionState == .polling ? "Tap Start test" : "Connect to the car first"
        }
        switch test.phase {
        case .armed: return "Stop the car, or pass 100 km/h for 100-200"
        case .ready: return "READY - GO"
        case .running: return test.isRolling ? "RUNNING 100-200" : "RUNNING"
        case .finished: return "FINISHED"
        case .cancelled(.user): return "Test stopped"
        case .cancelled(.slowedDown): return "Run ended: car slowed down"
        case .cancelled(.signalLost): return "Run ended: speed signal lost"
        case .cancelled(.timeout): return "Test timed out"
        }
    }

    private var headlineColor: Color {
        switch test?.phase {
        case .ready, .running, .finished: palette.accent
        case .cancelled: palette.warn
        default: palette.textPrimary
        }
    }

    private var results: some View {
        let r = test?.results ?? AccelerationResults()
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: HUDTheme.gap), GridItem(.flexible())],
                         spacing: HUDTheme.gap) {
            tile("0-100 KM/H", r.zeroTo100)
            tile("100-200 KM/H", r.hundredTo200)
            tile("0-200 KM/H", r.zeroTo200)
            tile("1/4 MILE", r.quarterMile, note: r.trapSpeedKmh.map { String(format: "at %.0f km/h", $0) })
        }
    }

    private func tile(_ title: String, _ seconds: Double?, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HUDLabel(title)
            Text(Self.time(seconds))
                .font(HUDTheme.numeral(size: 40))
                .foregroundStyle(seconds == nil ? palette.textSecondary : palette.accent)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(note ?? "seconds").font(.caption).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard()
        .accessibilityElement(children: .combine)
    }

    private var button: some View {
        Button {
            if isActive { model.stopAccelerationTest() } else { model.startAccelerationTest() }
        } label: {
            Text(isActive ? "Stop" : "Start test")
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: HUDTheme.minTouch)
        }
        .buttonStyle(.borderedProminent)
        .tint(isActive ? palette.crit : palette.accent)
        .disabled(!isActive && model.sessionState != .polling)
    }

    // MARK: History

    private func row(_ run: AccelerationRun) -> some View {
        let r = run.results
        let trap = r.trapSpeedKmh.map { String(format: " at %.0f km/h", $0) } ?? ""
        return VStack(alignment: .leading, spacing: 4) {
            Text(run.date.formatted(date: .abbreviated, time: .shortened))
                .font(.headline).foregroundStyle(palette.textPrimary)
            Text("0-100 \(Self.time(r.zeroTo100))   100-200 \(Self.time(r.hundredTo200))   0-200 \(Self.time(r.zeroTo200))")
            Text("1/4 mile \(Self.time(r.quarterMile))\(trap)   Speed from \(Self.name(run.source))")
        }
        .font(HUDTheme.consoleFont).foregroundStyle(palette.textSecondary)
        .lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }

    private static func time(_ seconds: Double?) -> String {
        seconds.map { String(format: "%.1f", $0) } ?? "--"
    }

    private static func name(_ source: AccelerationSource) -> String {
        source == .gps ? "phone GPS" : "car"
    }
}

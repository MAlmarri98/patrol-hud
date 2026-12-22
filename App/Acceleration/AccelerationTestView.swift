// AccelerationTestView.swift. Acceleration test: 0-100, 100-200, 0-200 km/h, quarter mile and saved runs.
import SwiftUI
import PIDDecoding
import VehicleState

struct AccelerationTestView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var mutedUntil: Date?

    private var test: AccelerationTest? { model.acceleration }
    private var isActive: Bool { test?.phase.isActive == true }

    var body: some View {
        List {
            Section {
                VStack(spacing: HUDTheme.gap) {
                    status
                    results
                    Label {
                        Text("Closed road or track only.").foregroundStyle(palette.textPrimary)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(palette.warn)
                    }
                    .font(.subheadline.weight(.semibold))
                    button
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
                Section {
                    ForEach(model.accelerationHistory) { run in
                        row(run)
                            .listRowBackground(palette.surface)
                            .listRowSeparatorTint(palette.hairline)
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { model.accelerationHistory[$0].id }
                        for id in ids { model.deleteAccelerationRun(id) }
                    }
                } header: { HUDSectionHeader("Past runs").textCase(nil) }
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
        let speed = isActive ? test?.speedKmh.map { String(format: "%.0f", $0) } : nil
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                if let headlineSymbol {
                    Image(systemName: headlineSymbol).foregroundStyle(headlineColor).accessibilityHidden(true)
                }
                Text(headline).foregroundStyle(palette.textPrimary).multilineTextAlignment(.center)
            }
            .font(.title3.weight(.semibold))
            HUDValueText(speed ?? "--", unit: "km/h", size: HUDTheme.testSpeedSize, isStale: speed == nil)
            elapsed
            if let test {
                Text("Speed from \(Self.name(test.source))")
                    .font(.footnote).foregroundStyle(palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .hudCard()
    }

    /// The hidden text keeps the line height, so nothing moves when a run starts or ends.
    private var elapsed: some View {
        Text("0.0 s")
            .font(HUDTheme.numeral(size: HUDTheme.cardValueSize))
            .hidden()
            .frame(maxWidth: .infinity)
            .overlay {
                if let test, test.phase == .running, let start = test.startedAt {
                    TimelineView(.periodic(from: .now, by: 0.1)) { context in
                        Text(String(format: "%.1f s", max(0, context.date.timeIntervalSince(start))))
                            .font(HUDTheme.numeral(size: HUDTheme.cardValueSize))
                            .foregroundStyle(palette.accent)
                    }
                }
            }
    }

    private var headline: String {
        guard let test else {
            return model.sessionState == .polling ? "Tap Start test" : "Connect to the car first"
        }
        switch test.phase {
        case .armed: return "Stop the car, or pass 100 km/h for 100-200"
        case .ready: return "Ready. Go."
        case .running: return test.isRolling ? "Running 100-200" : "Running"
        case .finished: return "Finished"
        case .cancelled(.user): return "Test stopped"
        case .cancelled(.slowedDown): return "Run ended: car slowed down"
        case .cancelled(.signalLost): return "Run ended: speed signal lost"
        case .cancelled(.timeout): return "Test timed out"
        }
    }

    private var headlineSymbol: String? {
        switch test?.phase {
        case .ready: "flag.checkered"
        case .running: "stopwatch"
        case .finished: "checkmark.circle.fill"
        case .cancelled(.user): "stop.circle"
        case .cancelled: "exclamationmark.triangle.fill"
        default: nil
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
        let columns = Array(repeating: GridItem(.flexible(), spacing: HUDTheme.gap, alignment: .topLeading),
                            count: HUDTheme.columns(2, for: typeSize))
        return LazyVGrid(columns: columns, spacing: HUDTheme.gap) {
            AccelerationResultTile(title: "0-100 km/h", seconds: r.zeroTo100)
            AccelerationResultTile(title: "100-200 km/h", seconds: r.hundredTo200)
            AccelerationResultTile(title: "0-200 km/h", seconds: r.zeroTo200)
            AccelerationResultTile(title: "1/4 mile", seconds: r.quarterMile,
                                   note: r.trapSpeedKmh.map { String(format: "at %.0f km/h", $0) })
        }
    }

    @ViewBuilder private var button: some View {
        if !isActive {
            Button("Start test") { model.startAccelerationTest() }
                .buttonStyle(AccelerationButtonStyle(fill: palette.accent, text: palette.onAccent))
                .disabled(model.sessionState != .polling)
        } else if palette.opaqueControls {
            Button { model.stopAccelerationTest() } label: { Label("Stop", systemImage: "stop.fill") }
                .buttonStyle(AccelerationButtonStyle(fill: palette.surfaceHi, text: palette.textPrimary))
        } else {
            Button { model.stopAccelerationTest() } label: {
                Label("Stop", systemImage: "stop.fill")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: HUDTheme.minTouch)
            }
            .buttonStyle(.glass)
        }
    }

    // MARK: History

    private func row(_ run: AccelerationRun) -> some View {
        let r = run.results
        let trap = r.trapSpeedKmh.map { String(format: "1/4 mile at %.0f km/h. ", $0) } ?? ""
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .topLeading),
                            count: HUDTheme.columns(4, for: typeSize))
        return VStack(alignment: .leading, spacing: 8) {
            Text(run.date.formatted(date: .abbreviated, time: .shortened))
                .font(.headline).foregroundStyle(palette.textPrimary)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                HUDStat(label: "0-100", value: Self.time(r.zeroTo100))
                HUDStat(label: "100-200", value: Self.time(r.hundredTo200))
                HUDStat(label: "0-200", value: Self.time(r.zeroTo200))
                HUDStat(label: "1/4 mile", value: Self.time(r.quarterMile))
            }
            Text("\(trap)Speed from \(Self.name(run.source))")
                .font(.footnote).foregroundStyle(palette.textSecondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    fileprivate static func time(_ seconds: Double?) -> String {
        seconds.map { String(format: "%.1f", $0) } ?? "--"
    }

    private static func name(_ source: AccelerationSource) -> String {
        source == .gps ? "phone GPS" : "car"
    }
}

/// One result. Flashes once when its time lands, never when an old result is shown again.
private struct AccelerationResultTile: View {
    var title: String
    var seconds: Double?
    var note: String?
    @Environment(\.hudPalette) private var palette
    @State private var landed = 0

    init(title: String, seconds: Double?, note: String? = nil) {
        self.title = title
        self.seconds = seconds
        self.note = note
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                HUDLabel(title)
                Spacer(minLength: 0)
                Image(systemName: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(palette.accent)
                    .opacity(seconds == nil ? 0 : 1)
                    .accessibilityHidden(true)
            }
            HUDValueText(AccelerationTestView.time(seconds), size: 40, isStale: seconds == nil)
            Text(note ?? "seconds").font(.caption).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard()
        .hudResultFlash(trigger: landed)
        .onChange(of: seconds != nil) { _, hasResult in
            if hasResult { landed += 1 }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Full-width solid capsule. Grey when disabled.
private struct AccelerationButtonStyle: ButtonStyle {
    var fill: Color
    var text: Color

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, fill: fill, text: text)
    }

    private struct Face: View {
        var configuration: ButtonStyleConfiguration
        var fill: Color
        var text: Color
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.hudPalette) private var palette

        var body: some View {
            configuration.label
                .font(.title3.weight(.semibold))
                .foregroundStyle(isEnabled ? text : palette.stale)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(isEnabled ? fill : palette.surfaceHi, in: .capsule)
                .overlay { Capsule().strokeBorder(palette.hairline, lineWidth: 1) }
                .opacity(configuration.isPressed ? 0.8 : 1)
                .contentShape(.capsule)
        }
    }
}

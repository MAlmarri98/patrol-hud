// OffRoadView.swift. Tilt, heading, altitude and speed from the phone's own sensors. Works without a car.
import SwiftUI
import UIKit
import PIDDecoding
import VehicleState

/// Does not read `sensors.readings` itself: that changes 15 times a second and would rebuild an open menu.
struct OffRoadView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var sensors = PhoneSensors()
    @State private var mutedUntil: Date?
    @State private var showsWarningSheet = false
    @State private var confirmsReset = false
    @State private var isSettingLevel = false
    @State private var levelNote: LevelResult?
    @State private var levelNoteID = 0
    @State private var savedCount = 0
    /// Changes when max is cleared by a level change, which ends any Undo.
    @State private var levelEpoch = 0

    private var isCompact: Bool { verticalSize == .compact }

    private var isDemo: Bool {
        if case .demo = model.settings.transport { return model.hasSession }
        return false
    }

    var body: some View {
        GeometryReader { geo in
            // At accessibility sizes the landscape cards cannot fit the height, so everything scrolls.
            if isCompact && !typeSize.isAccessibilitySize {
                landscape(width: geo.size.width)
            } else {
                portrait(width: geo.size.width)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { alertBanner }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isCompact { levelControl.hudPinnedBar() }
        }
        .background(palette.bg)
        .navigationTitle("Off-road")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Warning angle", systemImage: "exclamationmark.triangle") { showsWarningSheet = true }
                    Button("Reset level", systemImage: "arrow.counterclockwise") { confirmsReset = true }
                } label: {
                    Label("Options", systemImage: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showsWarningSheet) { OffRoadWarningSheet(sensors: sensors) }
        .confirmationDialog("Reset level? Angles will be measured from the phone again.",
                            isPresented: $confirmsReset, titleVisibility: .visible) {
            Button("Reset level", role: .destructive) {
                sensors.resetLevel()
                levelEpoch += 1
            }
        }
        .sensoryFeedback(.success, trigger: savedCount)
        .onChange(of: isDemo, initial: true) { _, new in sensors.isDemo = new }
        .onAppear {
            updateOrientation()
            sensors.start(.offRoad, needs: [.motion, .location, .compass])
        }
        .onDisappear {
            sensors.stop(.offRoad)
            // Back to the rule in ScreenAwakeController.
            UIApplication.shared.isIdleTimerDisabled = model.settings.keepAwake && model.sessionState == .polling
        }
        .task {
            // A landscape flip does not change the layout, and the session may switch the idle timer back on,
            // so both are checked here.
            while !Task.isCancelled {
                updateOrientation()
                if !UIApplication.shared.isIdleTimerDisabled { UIApplication.shared.isIdleTimerDisabled = true }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func updateOrientation() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        sensors.setOrientation(scene.effectiveGeometry.interfaceOrientation)
    }

    // MARK: Layout

    private func portrait(width: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: HUDTheme.gap) {
                OffRoadStatus(sensors: sensors)
                OffRoadTiltCards(sensors: sensors, isStacked: typeSize >= .accessibility3,
                                 valueSize: width < 360 ? HUDTheme.cardValueSize : 48)
                details
                if isCompact { levelControl }
            }
            .padding(.horizontal, HUDTheme.marginPortrait)
            .padding(.vertical, HUDTheme.gap)
        }
    }

    private func landscape(width: CGFloat) -> some View {
        let content = max(width - HUDTheme.marginLandscape * 2 - HUDTheme.gap, 0)
        return HStack(alignment: .top, spacing: HUDTheme.gap) {
            OffRoadTiltCards(sensors: sensors, isStacked: false, valueSize: HUDTheme.cardValueSize)
                .frame(width: content * 0.62)
                .frame(maxHeight: .infinity)
            ScrollView {
                VStack(spacing: HUDTheme.gap) {
                    OffRoadStatus(sensors: sensors)
                    details
                    levelControl
                }
            }
            .frame(width: content * 0.38)
        }
        .padding(.horizontal, HUDTheme.marginLandscape)
        .padding(.vertical, 8)
    }

    @ViewBuilder private var details: some View {
        OffRoadInfoCard(sensors: sensors)
        OffRoadMaxCard(sensors: sensors, levelEpoch: levelEpoch)
        VStack(alignment: .leading, spacing: 6) {
            Text("Angles are approximate and drift while braking, accelerating or cornering. Not a rollover warning.")
            Text("The phone must face straight back. Turned toward the driver, it mixes roll and pitch.")
        }
        .font(.footnote)
        .foregroundStyle(palette.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Level

    private var levelControl: some View {
        VStack(spacing: 8) {
            if let text = levelNote.map(Self.text) {
                Label(text, systemImage: levelNote == .saved ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
            }
            Button(isSettingLevel ? "Hold still" : "Set level", action: setLevel)
                .buttonStyle(HUDPrimaryButtonStyle())
                .disabled(isSettingLevel || !sensors.isMotionAvailable)
        }
        .frame(maxWidth: .infinity)
    }

    private func setLevel() {
        guard !isSettingLevel else { return }
        isSettingLevel = true
        levelNote = nil
        let speed = model.snapshot.reading(.standard(.speed))
        Task {
            let result = await sensors.setLevel(vehicleSpeedKmh: speed.status == .fresh ? speed.value : nil)
            isSettingLevel = false
            levelNote = result
            levelNoteID += 1
            if result == .saved {
                savedCount += 1
                levelEpoch += 1
            }
            AccessibilityNotification.Announcement(Self.text(result)).post()
            let id = levelNoteID
            try? await Task.sleep(for: .seconds(4))
            if levelNoteID == id { levelNote = nil }
        }
    }

    private static func text(_ result: LevelResult) -> String {
        switch result {
        case .saved: "Level set"
        case .moving: "Stop the vehicle to set level"
        case .notSteady: "Not steady. Keep the vehicle still and try again"
        }
    }

    // MARK: Alert

    /// Same banner as the dashboard.
    @ViewBuilder private var alertBanner: some View {
        if let top = model.snapshot.alerts.max(by: { $0.level < $1.level }), top.level != .none,
           mutedUntil.map({ $0 < .now }) ?? true {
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
}

// MARK: - Status

private struct OffRoadStatus: View {
    var sensors: PhoneSensors
    @Environment(\.hudPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if sensors.readings.isSimulated { HUDTag("DEMO", kind: .reference) }
                Label(title, systemImage: symbol).foregroundStyle(palette.textPrimary)
                Spacer(minLength: 0)
            }
            .font(.subheadline.weight(.semibold))
            if let hint { Text(hint).font(.footnote).foregroundStyle(palette.textSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        if !sensors.isMotionAvailable { return "Motion not available" }
        return switch sensors.readings.level {
        case .notSet: "Level not set"
        case .set(let date): "Level set \(Self.when(date))"
        case .capturing: "Hold still"
        case .phoneMoved: "Phone moved"
        }
    }

    private var symbol: String {
        !sensors.isMotionAvailable || sensors.readings.level == .phoneMoved ? "exclamationmark.triangle.fill" : "level"
    }

    private var hint: String? {
        guard sensors.isMotionAvailable else { return nil }
        return switch sensors.readings.level {
        case .notSet: "Park on flat ground and tap Set level."
        case .phoneMoved: "Park on flat ground and set level again."
        case .set, .capturing: nil
        }
    }

    /// A level from another day also shows its date.
    private static func when(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }
}

// MARK: - Tilt

private struct OffRoadTiltCards: View {
    var sensors: PhoneSensors
    var isStacked: Bool
    var valueSize: CGFloat
    @State private var crossings = 0

    var body: some View {
        let readings = sensors.readings
        let warning = sensors.warning
        let layout = isStacked
            ? AnyLayout(VStackLayout(spacing: HUDTheme.gap))
            : AnyLayout(HStackLayout(spacing: HUDTheme.gap))
        layout {
            TiltInstrument(axis: .roll, degrees: readings.attitude?.rollDegrees,
                           warnAt: warning.enabled ? warning.roll : nil, isWarning: readings.rollWarning,
                           isStale: readings.attitude == nil, valueSize: valueSize)
            TiltInstrument(axis: .pitch, degrees: readings.attitude?.pitchDegrees,
                           warnAt: warning.enabled ? warning.pitch : nil, isWarning: readings.pitchWarning,
                           isStale: readings.attitude == nil, valueSize: valueSize)
        }
        .sensoryFeedback(.warning, trigger: crossings)
        .onChange(of: readings.rollWarning) { _, isOn in if isOn { crossed("Roll", warning.roll) } }
        .onChange(of: readings.pitchWarning) { _, isOn in if isOn { crossed("Pitch", warning.pitch) } }
    }

    private func crossed(_ name: String, _ limit: Double) {
        crossings += 1
        AccessibilityNotification.Announcement("\(name) over your \(Int(limit)) degree warning").post()
    }
}

// MARK: - Heading, altitude, speed

private struct OffRoadInfoCard: View {
    var sensors: PhoneSensors
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL

    var body: some View {
        let readings = sensors.readings
        let columns = Array(repeating: GridItem(.flexible(), spacing: HUDTheme.gap, alignment: .topLeading),
                            count: HUDTheme.columns(2, for: typeSize))
        VStack(alignment: .leading, spacing: HUDTheme.gap) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: HUDTheme.gap) {
                heading(readings.heading)
                altitude(readings.altitudeMeters)
                HUDStat(label: "GPS speed", value: Self.whole(readings.gpsSpeedKmh), unit: "km/h",
                        size: HUDTheme.tileValueSize)
                vehicleSpeed
            }
            if readings.heading?.isInaccurate == true {
                Text("Magnets and metal in the car affect the compass.")
                    .font(.footnote).foregroundStyle(palette.textSecondary)
            }
            if sensors.isLocationDenied { deniedNote }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard()
    }

    private func heading(_ heading: HeadingResult?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HUDStat(label: "Heading", value: heading.map {
                "\(OffRoadHeading.wholeDegrees($0.degrees))\u{00B0} \(OffRoadHeading.cardinal($0.degrees))"
            } ?? "--", size: HUDTheme.tileValueSize)
            if let heading {
                if heading.isInaccurate {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(palette.warn)
                        HUDTag("Inaccurate", kind: .warn)
                    }
                } else {
                    HUDTag(heading.source == .gps ? "GPS" : "Compass")
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(heading))
    }

    private func altitude(_ metres: Double?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HUDStat(label: "Altitude", value: Self.whole(metres), unit: "m", size: HUDTheme.tileValueSize)
            if metres != nil { HUDTag("approx.") }
        }
        .accessibilityElement(children: .combine)
    }

    /// Left out when the car does not report it; "--" while the value is old.
    @ViewBuilder private var vehicleSpeed: some View {
        let speed = model.snapshot.reading(.standard(.speed))
        if speed.status == .fresh || speed.status == .stale {
            HUDStat(label: "Vehicle speed", value: Self.whole(speed.status == .fresh ? speed.value : nil), unit: "km/h",
                    size: HUDTheme.tileValueSize)
        }
    }

    private var deniedNote: some View {
        VStack(alignment: .leading, spacing: 8) {
            HUDNote("Location is off for this app, so heading, altitude and GPS speed are not available.",
                    systemImage: "location.slash.fill")
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(HUDSecondaryButtonStyle())
        }
    }

    private static func whole(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "--" }
        return "\(Int(value.rounded()))"
    }

    private static func spoken(_ heading: HeadingResult?) -> String {
        guard let heading else { return "Heading, no data" }
        let names = ["N": "north", "NE": "north east", "E": "east", "SE": "south east", "S": "south",
                     "SW": "south west", "W": "west", "NW": "north west"]
        let name = names[OffRoadHeading.cardinal(heading.degrees)] ?? ""
        let source = heading.source == .gps ? "GPS" : "compass"
        return "Heading, \(OffRoadHeading.wholeDegrees(heading.degrees)) degrees, \(name), from \(source)"
            + (heading.isInaccurate ? ", inaccurate" : "")
    }
}

// MARK: - Max

private struct OffRoadMaxCard: View {
    var sensors: PhoneSensors
    var levelEpoch: Int
    @Environment(\.hudPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var undo: TiltMax?
    @State private var undoID = 0

    var body: some View {
        let tilt = sensors.readings.max
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                HUDSectionHeader("Max tilt")
                Button(undo == nil ? "Reset" : "Undo", action: resetOrUndo)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    .frame(minWidth: HUDTheme.minTouch, minHeight: HUDTheme.minTouch)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
                    .accessibilityLabel(undo == nil ? "Reset max tilt" : "Undo reset of max tilt")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .topLeading),
                                     count: typeSize.isAccessibilitySize ? 2 : 4),
                      alignment: .leading, spacing: HUDTheme.gap) {
                stat("Left", tilt.left)
                stat("Right", tilt.right)
                stat("Up", tilt.up)
                stat("Down", tilt.down)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard()
        .onChange(of: levelEpoch) { undo = nil }
    }

    private func stat(_ label: String, _ degrees: Double) -> some View {
        HUDStat(label: label, value: sensors.isMotionAvailable ? "\(Int(degrees.rounded()))\u{00B0}" : "--",
                isReference: true)
    }

    private func resetOrUndo() {
        undoID += 1
        if let old = undo {
            sensors.restoreMax(old)
            undo = nil
            return
        }
        undo = sensors.resetMax()
        let id = undoID
        Task {
            try? await Task.sleep(for: .seconds(5))
            if undoID == id { undo = nil }
        }
    }
}

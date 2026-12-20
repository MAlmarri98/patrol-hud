// PatrolLiveActivity.swift (WP7). Lock screen, Dynamic Island and the .small family (CarPlay Dashboard / Smart Stack).
// Every value is shown as "--" when the content is stale (no update within LiveActivityController.staleAfter).
import SwiftUI
import WidgetKit
import ActivityKit
import PIDDecoding
import VehicleState

struct PatrolLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PatrolActivityAttributes.self) { context in
            PatrolActivityContentView(state: context.state, isStale: context.isStale,
                                      title: context.attributes.title)
                .activityBackgroundTint(HUDTheme.bg)
                .activitySystemActionForegroundColor(HUDTheme.accent)
        } dynamicIsland: { context in
            let m = ActivityViewModel(state: context.state, isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    GaugeColumn(label: "COOLANT", value: m.coolantText, unit: "°C",
                                fraction: m.coolantFraction, tint: m.coolantTint,
                                arcSize: 36, lineWidth: 4, valueSize: 20)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    GaugeColumn(label: "VOLTAGE", value: m.voltageText, unit: "V",
                                fraction: m.voltageFraction, tint: m.voltageTint,
                                arcSize: 36, lineWidth: 4, valueSize: 20)
                }
                DynamicIslandExpandedRegion(.center) {
                    HStack(spacing: 6) {
                        Text(m.engineText)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(HUDTheme.textPrimary)
                        if let tag = m.tag {
                            Text(tag).font(.system(size: 11, weight: .semibold)).foregroundStyle(HUDTheme.warn)
                        }
                        AlertGlyph(level: m.alertLevel)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(m.footerText)
                        .font(.system(size: 13))
                        .foregroundStyle(m.footerTint)
                        .lineLimit(1)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    WidgetArc(fraction: m.coolantFraction, tint: m.coolantTint, size: 16, lineWidth: 3, segments: 12)
                    Text(m.coolantText)
                        .font(HUDTheme.numeral(size: 13))
                        .foregroundStyle(m.coolantTint)
                }
            } compactTrailing: {
                Text(m.voltageText == "--" ? "--" : "\(m.voltageText)V")
                    .font(HUDTheme.numeral(size: 13))
                    .foregroundStyle(m.voltageTint)
            } minimal: {
                Circle()
                    .stroke(m.worstTint, lineWidth: 3)
                    .padding(2)
                    .accessibilityLabel("Patrol HUD")
            }
            .keylineTint(m.worstTint)
        }
        .supplementalActivityFamilies([.small])
    }
}

/// Values ready for display, built once from the content state. Stale content shows "--" everywhere.
struct ActivityViewModel {
    let coolantText: String
    let voltageText: String
    let coolantFraction: Double?
    let voltageFraction: Double?
    let coolantTint: Color
    let voltageTint: Color
    let engineText: String
    let tag: String?
    let alertLevel: AlertLevel
    let alertText: String?
    let worstTint: Color
    let updatedText: String
    let isStale: Bool

    init(state s: PatrolActivityAttributes.ContentState, isStale: Bool) {
        let coolant = isStale ? nil : s.coolant
        let voltage = isStale ? nil : s.voltage
        coolantText = ActivityDisplay.coolantText(coolant)
        voltageText = ActivityDisplay.voltageText(voltage)
        coolantFraction = ActivityDisplay.coolantFraction(coolant)
        voltageFraction = ActivityDisplay.voltageFraction(voltage)
        coolantTint = WidgetStyle.tint(s.coolantLevel, hasValue: coolant != nil)
        voltageTint = WidgetStyle.tint(s.voltageLevel, hasValue: voltage != nil)
        engineText = isStale ? "--" : ActivityDisplay.engineText(engine: s.engine, rpmBand: s.rpmBand, connection: s.connection)
        tag = ActivityDisplay.connectionTag(s.connection)
        alertLevel = isStale ? .none : s.alertLevel
        alertText = isStale ? nil : s.alertText
        worstTint = WidgetStyle.worstTint(alertLevel, live: !isStale)
        updatedText = ActivityDisplay.timeText(s.updated)
        self.isStale = isStale
    }

    /// The bottom line: the alert text, or "All normal · Updated HH:MM", or "Last update HH:MM" when stale.
    var footerText: String {
        if let alertText { return alertText }
        if isStale { return "Last update \(updatedText)" }
        return "All normal · Updated \(updatedText)"
    }

    var footerTint: Color {
        switch alertLevel {
        case .critical: return HUDTheme.crit
        case .warning: return HUDTheme.warn
        case .none: return HUDTheme.textSecondary
        }
    }
}

/// An arc with the value below it and a small label (lock screen and expanded Dynamic Island).
struct GaugeColumn: View {
    var label: String
    var value: String
    var unit: String
    var fraction: Double?
    var tint: Color
    var arcSize: CGFloat
    var lineWidth: CGFloat
    var valueSize: CGFloat

    var body: some View {
        VStack(spacing: 2) {
            WidgetArc(fraction: fraction, tint: tint, size: arcSize, lineWidth: lineWidth)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(HUDTheme.numeral(size: valueSize))
                    .foregroundStyle(value == "--" ? HUDTheme.stale : HUDTheme.textPrimary)
                if value != "--" {
                    Text(unit).font(.system(size: 11)).foregroundStyle(HUDTheme.textSecondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(HUDTheme.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.capitalized)
        .accessibilityValue(value == "--" ? "No data" : "\(value) \(unit)")
    }
}

/// Switches on activityFamily: .medium = lock screen, .small = CarPlay Dashboard / Watch Smart Stack.
struct PatrolActivityContentView: View {
    @Environment(\.activityFamily) private var family
    var state: PatrolActivityAttributes.ContentState
    var isStale: Bool
    var title: String = PatrolActivityAttributes.defaultTitle

    var body: some View {
        let m = ActivityViewModel(state: state, isStale: isStale)
        switch family {
        case .small:
            SmallActivityView(m: m)
        default:
            LockScreenActivityView(m: m, title: title)
        }
    }
}

/// DESIGN 12, about 160x72 pt: coolant arc | status | voltage arc. Black background, no glow, minimum 11 pt.
private struct SmallActivityView: View {
    let m: ActivityViewModel

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            column(value: m.coolantText, fraction: m.coolantFraction, tint: m.coolantTint, label: "Coolant", unit: "°C")
            VStack(spacing: 2) {
                Text(m.engineText)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(HUDTheme.textPrimary)
                AlertGlyph(level: m.alertLevel, size: 12)
                if let tag = m.tag {
                    Text(tag).font(.system(size: 11, weight: .semibold)).foregroundStyle(HUDTheme.warn)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            column(value: m.voltageText, fraction: m.voltageFraction, tint: m.voltageTint, label: "Voltage", unit: "V")
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    private func column(value: String, fraction: Double?, tint: Color, label: String, unit: String) -> some View {
        VStack(spacing: 2) {
            WidgetArc(fraction: fraction, tint: tint, size: 28, lineWidth: 4)
            Text(value)
                .font(HUDTheme.numeral(size: 17))
                .foregroundStyle(value == "--" ? HUDTheme.stale : tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value == "--" ? "No data" : "\(value) \(unit)")
    }
}

/// The lock screen banner: header with engine chip and alert, two 44 pt arcs with 28 pt values, and a footer line.
private struct LockScreenActivityView: View {
    let m: ActivityViewModel
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(HUDTheme.accent)
                if let tag = m.tag {
                    Text(tag).font(.system(size: 11, weight: .semibold)).foregroundStyle(HUDTheme.warn)
                }
                Text(m.engineText)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(HUDTheme.textPrimary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(HUDTheme.surfaceHi))
                Spacer(minLength: 0)
                AlertGlyph(level: m.alertLevel, size: 15)
            }
            HStack(spacing: 0) {
                GaugeColumn(label: "COOLANT", value: m.coolantText, unit: "°C",
                            fraction: m.coolantFraction, tint: m.coolantTint,
                            arcSize: 44, lineWidth: 5, valueSize: 28)
                    .frame(maxWidth: .infinity)
                GaugeColumn(label: "VOLTAGE", value: m.voltageText, unit: "V",
                            fraction: m.voltageFraction, tint: m.voltageTint,
                            arcSize: 44, lineWidth: 5, valueSize: 28)
                    .frame(maxWidth: .infinity)
            }
            Text(m.footerText)
                .font(.system(size: 13))
                .foregroundStyle(m.footerTint)
                .lineLimit(1)
        }
        .padding(14)
        .overlay {
            if m.alertLevel != .none {
                ContainerRelativeShape().stroke(m.footerTint, lineWidth: 3)
            }
        }
    }
}

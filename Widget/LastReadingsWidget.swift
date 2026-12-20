// LastReadingsWidget.swift (WP7). systemSmall widget with the last readings from the App Group.
// The timestamp is ABSOLUTE ("As of 12:41"), never relative (DECISIONS). If the App Group is unavailable
// or has no file yet, every value shows "--" and the widget says "Open app to connect".
import SwiftUI
import WidgetKit
import PIDDecoding
import VehicleState

struct LastReadingsEntry: TimelineEntry {
    var date: Date
    /// nil = no group, no file or unreadable: show "--".
    var snapshot: WidgetSnapshot?
}

struct LastReadingsProvider: TimelineProvider {
    func placeholder(in context: Context) -> LastReadingsEntry {
        LastReadingsEntry(date: .now, snapshot: nil)
    }

    // TODO(verify on a Mac): the iOS 26 SDK marks these completions @Sendable; drop @Sendable if the witness mismatches.
    func getSnapshot(in context: Context, completion: @escaping @Sendable (LastReadingsEntry) -> Void) {
        completion(LastReadingsEntry(date: .now, snapshot: Self.read()))
    }

    /// Reloads are pushed by the app (WidgetCenter.reloadTimelines(ofKind:) after each write), so the policy is
    /// `.never`. One extra entry at updated + 10 min re-renders the same data dimmed with a "Stale" tag.
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<LastReadingsEntry>) -> Void) {
        completion(Timeline(entries: Self.entries(for: Self.read(), now: .now), policy: .never))
    }

    static func entries(for snapshot: WidgetSnapshot?, now: Date) -> [LastReadingsEntry] {
        var result = [LastReadingsEntry(date: now, snapshot: snapshot)]
        if let snapshot {
            let staleAt = snapshot.updated.addingTimeInterval(WidgetSnapshot.staleAfter + 1)
            if staleAt > now { result.append(LastReadingsEntry(date: staleAt, snapshot: snapshot)) }
        }
        return result
    }

    static func read() -> WidgetSnapshot? {
        AppGroup.readSnapshot()
    }
}

struct LastReadingsWidgetView: View {
    var entry: LastReadingsEntry

    var body: some View {
        let s = entry.snapshot
        let old = s?.isOld(at: entry.date) ?? false
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle()
                    .fill(engineDotColor(s?.engine, old: old))
                    .frame(width: 6, height: 6)
                Text("PATROL")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(HUDTheme.accent)
                    .widgetAccentable()
                Spacer(minLength: 0)
                if let s, !old { AlertGlyph(level: s.alertLevel, size: 12) }
                if s != nil && old {
                    Text("Stale")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(HUDTheme.stale)
                }
            }
            Spacer(minLength: 2)
            metric(label: "COOLANT", text: ActivityDisplay.coolantText(s?.coolant), unit: "°C",
                   level: s?.coolantLevel ?? .none, old: old)
            metric(label: "VOLTAGE", text: ActivityDisplay.voltageText(s?.voltage), unit: "V",
                   level: s?.voltageLevel ?? .none, old: old)
            Spacer(minLength: 2)
            Text(footer(s))
                .font(.system(size: 11))
                .foregroundStyle(HUDTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(HUDTheme.bg, for: .widget)
    }

    private func metric(label: String, text: String, unit: String, level: AlertLevel, old: Bool) -> some View {
        let has = text != "--"
        return VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(HUDTheme.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(text)
                    .font(HUDTheme.numeral(size: 28))
                    .foregroundStyle(WidgetStyle.valueTint(level, hasValue: has, dimmed: old))
                if has {
                    Text(unit).font(.system(size: 11)).foregroundStyle(HUDTheme.textSecondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.capitalized)
        .accessibilityValue(has ? "\(text) \(unit)\(old ? ", stale" : "")" : "No data")
    }

    private func footer(_ s: WidgetSnapshot?) -> String {
        guard let s else { return "Open app to connect" }
        return "As of \(ActivityDisplay.timeText(s.updated, now: entry.date))"
    }

    private func engineDotColor(_ e: EngineStatus?, old: Bool) -> Color {
        guard !old else { return HUDTheme.stale }
        switch e {
        case .running: return HUDTheme.accent
        case .off: return HUDTheme.textSecondary
        case .unknown, nil: return HUDTheme.stale
        }
    }
}

struct LastReadingsWidget: Widget {
    static let kind = "LastReadingsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: LastReadingsProvider()) { entry in
            LastReadingsWidgetView(entry: entry)
        }
        .configurationDisplayName("Last readings")
        .description("Coolant, voltage and alert state from the last session.")
        .supportedFamilies([.systemSmall])
    }
}

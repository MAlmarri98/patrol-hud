// AlertBanner.swift (WP5). Solid banner, at least 48 pt: icon + word + value (never color alone). Wraps at large type.
// Tap acknowledges and mutes it for 60 s.
import SwiftUI
import PIDDecoding
import VehicleState

struct AlertBanner: View {
    var alert: ActiveAlert
    var info: MetricInfo
    var onAcknowledge: () -> Void

    var body: some View {
        let sev = alert.level.hudSeverity
        let value = ReadingFormatter.number(alert.value, decimals: info.decimals) ?? "--"
        let unit = info.unit.isEmpty ? "" : " \(info.unit)"
        let text = "\(sev.spoken.capitalized): \(info.label) \(value)\(unit)"
        Button(action: onAcknowledge) {
            HStack(spacing: 10) {
                Image(systemName: sev.symbol ?? "exclamationmark.triangle.fill")
                    .imageScale(.large)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        Text(text).lineLimit(1)
                        Spacer(minLength: 0)
                        muteHint.lineLimit(1)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(text)
                        muteHint
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .monospacedDigit()
            }
            .hudBanner(sev)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(info.name) \(sev.spoken)")
        .accessibilityValue("\(value) \(info.unit)")
        .accessibilityHint("Mutes the banner for 60 seconds")
    }

    private var muteHint: some View {
        Text("Tap to mute").font(.system(.caption, weight: .medium))
    }
}

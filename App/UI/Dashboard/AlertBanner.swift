// AlertBanner.swift (WP5). Solid banner, at least 48 pt: icon + word + value (never color alone). Wraps at large type.
// Tap acknowledges and mutes it for 60 s.
import SwiftUI
import PIDDecoding
import VehicleState

struct AlertBanner: View {
    var alert: ActiveAlert
    var info: MetricInfo
    var onAcknowledge: () -> Void
    /// Two short lines at a fixed height, for the narrow sideways column.
    var compact = false

    @Environment(\.hudPalette) private var palette

    var body: some View {
        let sev = alert.level.hudSeverity
        let value = ReadingFormatter.number(alert.value, decimals: info.decimals) ?? "--"
        let unit = info.unit.isEmpty ? "" : " \(info.unit)"
        let text = "\(sev.spoken.capitalized): \(info.label) \(value)\(unit)"
        Button(action: onAcknowledge) {
            if compact {
                compactLabel(sev, text: "\(info.compactLabel) \(value)\(unit)")
            } else {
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
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(info.name) \(sev.spoken)")
        .accessibilityValue("\(value) \(info.unit)")
        .accessibilityHint("Mutes the banner for 60 seconds")
    }

    private func compactLabel(_ sev: HUDSeverity, text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: sev.symbol ?? "exclamationmark.triangle.fill")
                Text(sev.spoken.capitalized)
            }
            .font(.system(size: 13, weight: .bold))
            Text(text)
                .font(.system(size: 17, weight: .bold).monospacedDigit())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(sev.onBanner(palette))
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(sev.bannerFill(palette), in: .rect(cornerRadius: HUDTheme.innerRadius, style: .continuous))
        .contentShape(Rectangle())
    }

    private var muteHint: some View {
        Text("Tap to mute").font(.system(.caption, weight: .medium))
    }
}

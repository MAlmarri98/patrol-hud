// AlertBanner.swift (WP5). 48 pt banner: icon + text (never color alone). Tap acknowledges and mutes it for 60 s.
import SwiftUI
import PIDDecoding
import VehicleState

struct AlertBanner: View {
    var alert: ActiveAlert
    var info: MetricInfo
    var onAcknowledge: () -> Void

    @Environment(\.hudPalette) private var palette

    var body: some View {
        let sev = alert.level.hudSeverity
        let tint = sev.color(palette)
        let value = ReadingFormatter.number(alert.value, decimals: info.decimals) ?? "--"
        let text = "\(info.label.uppercased()) \(value) \(info.unit) - \(sev.spoken.uppercased())"
        Button(action: onAcknowledge) {
            HStack(spacing: 10) {
                Image(systemName: sev.symbol ?? "exclamationmark.triangle.fill")
                Text(text).font(.system(size: 17, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                Text("Tap to mute").font(.caption).foregroundStyle(palette.textSecondary)
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(tint.opacity(0.18), in: .rect(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tint, lineWidth: 2) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(info.name) \(sev.spoken)")
        .accessibilityValue("\(value) \(info.unit)")
        .accessibilityHint("Mutes the banner for 60 seconds")
    }
}

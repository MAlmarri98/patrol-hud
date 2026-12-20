// ConnectionBanner.swift (WP5). Session state, unavailable reasons, demo badge.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

struct ConnectionBanner: View {
    var state: SessionState
    var isDemo: Bool

    @Environment(\.hudPalette) private var palette

    var body: some View {
        HStack(spacing: 8) {
            if isDemo {
                Text("DEMO")
                    .font(HUDTheme.labelFont).tracking(1.2)
                    .foregroundStyle(palette.bg)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(palette.accent, in: .capsule)
                    .accessibilityLabel("Demo mode, simulated data")
            }
            let d = describe(state)
            HStack(spacing: 6) {
                Image(systemName: d.symbol).imageScale(.small)
                Text(d.text).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(d.tint(palette))
            .accessibilityElement(children: .combine)
        }
    }

    private struct Desc {
        var text: String
        var symbol: String
        var warn = false
        var good = false
        func tint(_ p: HUDPalette) -> Color { warn ? p.warn : (good ? p.accent : p.textSecondary) }
    }

    private func seconds(_ d: Duration) -> Int { max(Int(d.components.seconds), 0) }

    private func describe(_ s: SessionState) -> Desc {
        switch s {
        case .idle: Desc(text: "Not connected", symbol: "bolt.slash")
        case .connecting: Desc(text: "Connecting to adapter", symbol: "antenna.radiowaves.left.and.right")
        case .initializing(let step): Desc(text: "Initialising \(step)", symbol: "gearshape")
        case .negotiating: Desc(text: "Detecting vehicle protocol", symbol: "magnifyingglass")
        case .discovering: Desc(text: "Reading supported data", symbol: "list.bullet")
        case .polling: Desc(text: "Live", symbol: "dot.radiowaves.left.and.right", good: true)
        case .waitingForECU(let retry):
            Desc(text: "No answer from vehicle, retry in \(seconds(retry)) s", symbol: "exclamationmark.triangle", warn: true)
        case .reconnecting(let attempt, let retry):
            Desc(text: "Reconnecting (try \(attempt)) in \(seconds(retry)) s", symbol: "arrow.triangle.2.circlepath", warn: true)
        case .unavailable(let why):
            switch why {
            case .bluetoothOff: Desc(text: "Bluetooth is off", symbol: "bolt.horizontal.circle", warn: true)
            case .unauthorized: Desc(text: "Bluetooth permission needed (Settings)", symbol: "lock", warn: true)
            case .unsupported: Desc(text: "Bluetooth LE not available", symbol: "xmark.circle", warn: true)
            case .noAdapterSelected: Desc(text: "No adapter selected", symbol: "questionmark.circle", warn: true)
            }
        }
    }
}

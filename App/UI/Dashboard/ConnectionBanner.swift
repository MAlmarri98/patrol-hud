// ConnectionBanner.swift (WP5). Session state, unavailable reasons, demo badge.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

struct ConnectionBanner: View {
    var state: SessionState
    var isDemo: Bool
    /// Off on very narrow screens; the mark and the words stay.
    var showsSymbol = true

    @Environment(\.hudPalette) private var palette

    var body: some View {
        let d = Self.describe(state)
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                // Shape as well as color: filled = live, ring = idle, diamond = problem, spinner = working.
                ConnectionMark(desc: d)
                    .frame(width: 14, height: 14)
                    .accessibilityHidden(true)
                if showsSymbol {
                    Image(systemName: d.symbol)
                        .imageScale(.small)
                        .accessibilityHidden(true)
                }
                Text(d.text)
                    .monospacedDigit()
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
            }
            .font(.system(.footnote, weight: .semibold))
            .foregroundStyle(d.tint(palette))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 36)
            .modifier(DashboardCapsule())
            .accessibilityElement(children: .combine)
            if isDemo {
                HUDTag("DEMO", kind: .reference)
                    .fixedSize()
                    .accessibilityLabel("Demo mode, simulated data")
            }
        }
        // The row also holds two buttons, so the text stops growing here and wraps instead.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// State in words, with its symbol. Also used by the sideways corner and message slot.
    struct Desc {
        var text: String
        var symbol: String
        var warn = false
        var good = false
        var busy = false
        func tint(_ p: HUDPalette) -> Color { warn ? p.warn : (good ? p.accent : p.textSecondary) }
    }

    private static func seconds(_ d: Duration) -> Int { max(Int(d.components.seconds), 0) }

    static func describe(_ s: SessionState) -> Desc {
        switch s {
        case .idle: Desc(text: "Not connected", symbol: "bolt.slash")
        case .connecting: Desc(text: "Connecting to adapter", symbol: "antenna.radiowaves.left.and.right", busy: true)
        case .initializing(let step): Desc(text: "Initialising \(step)", symbol: "gearshape", busy: true)
        case .negotiating: Desc(text: "Detecting vehicle protocol", symbol: "magnifyingglass", busy: true)
        case .discovering: Desc(text: "Reading supported data", symbol: "list.bullet", busy: true)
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

/// Shape as well as color: filled = live, ring = idle, diamond = problem, spinner = working.
struct ConnectionMark: View {
    var desc: ConnectionBanner.Desc
    @Environment(\.hudPalette) private var palette

    var body: some View {
        if desc.busy {
            ProgressView().controlSize(.mini).tint(desc.tint(palette))
        } else if desc.good {
            Circle().frame(width: 8, height: 8)
        } else if desc.warn {
            Rectangle().frame(width: 7, height: 7).rotationEffect(.degrees(45))
        } else {
            Circle().strokeBorder(lineWidth: 1.5).frame(width: 8, height: 8)
        }
    }
}

/// Glass capsule for the status pill and the Refuel button; opaque with a hairline when the palette asks for it.
struct DashboardCapsule: ViewModifier {
    var isInteractive = false
    @Environment(\.hudPalette) private var palette

    func body(content: Content) -> some View {
        if palette.opaqueControls {
            content
                .background(palette.surfaceHi, in: .capsule)
                .overlay { Capsule().strokeBorder(palette.hairline, lineWidth: 1) }
        } else {
            content.glassEffect(isInteractive ? .regular.interactive() : .regular, in: .capsule)
        }
    }
}

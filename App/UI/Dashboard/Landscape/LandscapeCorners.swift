// LandscapeCorners.swift (DESIGN 16.4, 16.5). Controls in the two top corners, shared by both pages when sideways.
// The Menu replaces the hidden tab bar, so it is the way to the other tabs.
import SwiftUI
import UIKit
import ELM327
import VehicleState

struct LandscapeCorners: View {
    var fit: LandscapeFit
    var pages: Int
    var page: DashboardPageID
    var isEditing: Bool
    var state: SessionState
    var isDemo: Bool
    var isActive: Bool
    var isCustomising: Bool
    var rotateFocus: AccessibilityFocusState<Bool>.Binding
    var openTab: (AppTab) -> Void
    var onPage: () -> Void
    var onCustomise: () -> Void
    var onStartStop: () -> Void
    var onTurn: () -> Void

    @Environment(\.hudPalette) private var palette

    private static let menuWidth: CGFloat = 84
    private static let textSize: CGFloat = 15

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            // While page 2 is edited its Done and Add buttons are here.
            if !isEditing {
                leading.frame(width: fit.corner, alignment: .leading)
            }
            Spacer(minLength: 0)
            trailing.frame(width: fit.corner, alignment: .trailing)
        }
        .frame(height: LandscapeFit.cornerHeight)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.top, fit.topMargin)
        .padding(.leading, fit.leadingMargin)
        .padding(.trailing, fit.trailingMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Leading

    private var leading: some View {
        HStack(spacing: LandscapeFit.gap) {
            menu
            connection
        }
    }

    private var menu: some View {
        Menu {
            Section {
                Button("Trips", systemImage: "road.lanes") { openTab(.trips) }
                Button("Faults", systemImage: "exclamationmark.triangle") { openTab(.faults) }
                Button("Diagnostics", systemImage: "waveform.path.ecg") { openTab(.diagnostics) }
                Button("Settings", systemImage: "gearshape") { openTab(.settings) }
            }
            Section {
                Button(customiseTitle, systemImage: "slider.horizontal.3", action: onCustomise)
            }
            Section {
                Button("Turn upright", systemImage: "iphone") {
                    onTurn()
                    OrientationController.shared.choose(.upright)
                }
                Button("Turn the other way round", systemImage: "rotate.right") {
                    OrientationController.shared.turnRound()
                }
                .accessibilityHint("Use if the screen is upside down")
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal")
                Text("Menu")
            }
            .font(.system(size: Self.textSize, weight: .semibold))
            .foregroundStyle(palette.textPrimary)
            .lineLimit(1)
            .frame(width: Self.menuWidth, height: LandscapeFit.cornerHeight)
            .contentShape(.capsule)
            .hudGlassControl()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Menu")
        .accessibilityHint("Trips, faults, diagnostics, settings and gauges")
        .accessibilityShowsLargeContentViewer { Label("Menu", systemImage: "line.3.horizontal") }
        .accessibilitySortPriority(7)
    }

    private var connection: some View {
        let desc = Self.connection(state, isDemo: isDemo)
        let isDemoLive = isDemo && desc.good
        return HStack(spacing: 6) {
            ConnectionMark(desc: desc)
                .frame(width: 14, height: 14)
            if Self.showsWords(desc, fit: fit) {
                Text(desc.text)
                    .font(.system(size: Self.textSize, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .foregroundStyle(isDemoLive ? palette.reference : desc.tint(palette))
        .padding(.horizontal, 12)
        .frame(minWidth: LandscapeFit.cornerHeight, minHeight: 36)
        .modifier(DashboardCapsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isDemoLive ? "Demo mode, simulated data" : desc.text)
        .accessibilityShowsLargeContentViewer { Label(desc.text, systemImage: desc.symbol) }
        .accessibilitySortPriority(6)
    }

    static func connection(_ state: SessionState, isDemo: Bool) -> ConnectionBanner.Desc {
        var desc = ConnectionBanner.describe(state)
        if isDemo, desc.good { desc.text = "Demo" }
        return desc
    }

    /// False = the capsule shows its symbol only and the words belong in the message slot.
    static func showsWords(_ desc: ConnectionBanner.Desc, fit: LandscapeFit) -> Bool {
        let font = UIFont.systemFont(ofSize: textSize, weight: .semibold)
        let words = (desc.text as NSString).size(withAttributes: [.font: font]).width
        let room = CGFloat(fit.corner - LandscapeFit.gap) - menuWidth
        // Side padding, mark and its gap.
        return words.rounded(.up) + 24 + 14 + 6 <= room
    }

    // MARK: Trailing

    private var trailing: some View {
        let corner = fit.trailingCorner(pages: pages)
        return HStack(spacing: LandscapeFit.gap) {
            if pages > 1 {
                Button(action: onPage) {
                    Text(page == .main ? "1/2" : "2/2")
                        .font(.system(size: Self.textSize, weight: .semibold).monospacedDigit())
                        .foregroundStyle(palette.textPrimary)
                        .modifier(SquareGlass())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dashboard page, \(page == .main ? 1 : 2) of 2")
                .accessibilityHint("Switches page")
                .accessibilityShowsLargeContentViewer { Text("Page \(page == .main ? 1 : 2) of 2") }
                .accessibilitySortPriority(5)
            }
            if corner.showsCustomise {
                Button(action: onCustomise) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(isCustomising ? palette.accent : palette.textSecondary)
                        .modifier(SquareGlass())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(customiseTitle)
                .accessibilityShowsLargeContentViewer { Label(customiseTitle, systemImage: "slider.horizontal.3") }
                .accessibilitySortPriority(4)
            }
            RotateButton(landscape: true, onTurn: onTurn)
                .accessibilityFocused(rotateFocus)
                .accessibilitySortPriority(3)
            startStop(hasText: corner.stopHasText)
                .accessibilitySortPriority(2)
        }
    }

    private func startStop(hasText: Bool) -> some View {
        let title = isActive ? "Stop" : "Start"
        let symbol = isActive ? "stop.fill" : "play.fill"
        return Button(action: onStartStop) {
            Group {
                if hasText {
                    Text(title).font(.system(size: Self.textSize, weight: .semibold))
                } else {
                    Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
                }
            }
            .foregroundStyle(isActive ? palette.textPrimary : palette.accent)
            .frame(width: hasText ? 88 : LandscapeFit.cornerHeight, height: LandscapeFit.cornerHeight)
            .contentShape(.capsule)
            .hudGlassControl()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }

    private var customiseTitle: String { page == .extra ? "Edit My page" : "Customise gauges" }
}

/// 44 x 44 glass button face.
private struct SquareGlass: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(width: LandscapeFit.cornerHeight, height: LandscapeFit.cornerHeight)
            .contentShape(.capsule)
            .hudGlassControl()
    }
}

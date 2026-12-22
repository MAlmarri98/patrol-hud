// DashboardPageDots.swift (DESIGN 14.1). Two dots in the gap under the status row. Display only; swipe to change page.
import SwiftUI

struct DashboardPageDots: View {
    @Binding var page: DashboardPageID
    @Environment(\.hudPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            dot(.main)
            dot(.extra)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: page)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Dashboard page")
        .accessibilityValue(page == .main ? "1 of 2" : "2 of 2")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: page = .extra
            case .decrement: page = .main
            @unknown default: break
            }
        }
    }

    private func dot(_ id: DashboardPageID) -> some View {
        Capsule()
            .fill(page == id ? palette.accent : palette.stale)
            .frame(width: page == id ? 16 : 6, height: 6)
    }
}

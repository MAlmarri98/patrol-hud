// DashboardPager.swift (DESIGN 14.1). Two dashboard pages side by side. Used only when page 2 exists.
import SwiftUI
import VehicleState

extension EnvironmentValues {
    /// Set while page 1 is hidden behind page 2: its gauges keep this snapshot and stop animating. Nil = live.
    @Entry var heldSnapshot: VehicleSnapshot? = nil
}

struct DashboardPager<Main: View, Extra: View>: View {
    /// The settled page. Setting it scrolls there.
    @Binding var page: DashboardPageID
    /// True while pages move, so both are visible.
    @Binding var isMoving: Bool
    var isEditing: Bool
    var width: CGFloat
    /// The tab bar is hidden sideways, so no edge effect may dim the bottom.
    var isSideways: Bool
    var main: Main
    var extra: Extra

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position: ScrollPosition
    /// Where the scroll view is, or is already heading.
    @State private var shown: DashboardPageID

    init(page: Binding<DashboardPageID>, isMoving: Binding<Bool>, isEditing: Bool, width: CGFloat, isSideways: Bool,
         @ViewBuilder main: () -> Main, @ViewBuilder extra: () -> Extra) {
        _page = page
        _isMoving = isMoving
        self.isEditing = isEditing
        self.width = width
        self.isSideways = isSideways
        self.main = main()
        self.extra = extra()
        _position = State(initialValue: ScrollPosition(id: page.wrappedValue, anchor: .leading))
        _shown = State(initialValue: page.wrappedValue)
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                main
                    .frame(width: width)
                    .accessibilityHidden(page != .main)
                    .id(DashboardPageID.main)
                extra
                    .frame(width: width)
                    .accessibilityHidden(page != .extra)
                    .id(DashboardPageID.extra)
            }
            .scrollTargetLayout()
            // scrollDisabled below travels through the environment; the pages still scroll vertically.
            .environment(\.isScrollEnabled, true)
        }
        // View aligned, not paging: page steps stay right with side safe areas in landscape.
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollPosition($position)
        .scrollIndicators(.hidden)
        .scrollDisabled(isEditing)
        .scrollEdgeEffectHidden(isSideways, for: .all)
        .clipShape(SideClip())
        .onScrollPhaseChange { _, phase, context in
            let moving = phase != .idle
            if moving != isMoving { isMoving = moving }
            guard !moving, width > 0 else { return }
            let g = context.geometry
            let settled: DashboardPageID = (g.contentOffset.x + g.contentInsets.leading) / width >= 0.5 ? .extra : .main
            shown = settled
            if page != settled { page = settled }
        }
        .onChange(of: page) { _, new in
            guard new != shown else { return }
            shown = new
            if reduceMotion {
                position.scrollTo(id: new, anchor: .leading)
            } else {
                withAnimation(.easeInOut(duration: 0.3)) { position.scrollTo(id: new, anchor: .leading) }
            }
        }
        // Rotation changes the page width under a fixed offset.
        .onChange(of: width) { position.scrollTo(id: page, anchor: .leading) }
        .onDisappear { isMoving = false }
    }
}

/// Cuts only the sides, so the next page does not show in the side safe areas. Content still runs under the tab bar.
private struct SideClip: Shape {
    func path(in rect: CGRect) -> Path { Path(rect.insetBy(dx: 0, dy: -500)) }
}

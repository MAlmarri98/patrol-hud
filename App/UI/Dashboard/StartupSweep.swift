// StartupSweep.swift (WP5). Plays once per launch: a SweepClock is placed in the environment for ~2.2 s;
// gauges read it each frame (0.9 s up, 0.1 s hold, 0.7 s return). Reduce Motion: 0.3 s tick cross-fade only.
import SwiftUI

private struct StartupSweepModifier: ViewModifier {
    @State private var clock: SweepClock?

    func body(content: Content) -> some View {
        content
            .environment(\.sweepClock, clock)
            .task {
                guard !SweepClock.hasPlayed else { return }
                SweepClock.markPlayed()
                clock = SweepClock(start: .now)
                try? await Task.sleep(for: .seconds(SweepClock.totalDuration))
                clock = nil
            }
    }
}

extension View {
    /// Attach once at the dashboard root.
    func startupSweep() -> some View { modifier(StartupSweepModifier()) }
}

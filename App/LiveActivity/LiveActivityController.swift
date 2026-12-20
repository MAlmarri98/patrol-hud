// LiveActivityController.swift (WP7). Starts, updates and ends the Live Activity.
// Updates go out only on meaningful change: a structural change (engine, connection, alert, a value
// appearing or turning "--") goes immediately; value drift goes through ChangeThrottle (5 s min,
// 60 s heartbeat, coolant 2 °C, voltage 0.2 V).
import Foundation
import UIKit
import os
@preconcurrency import ActivityKit
import PIDDecoding
import VehicleState

@MainActor final class LiveActivityController: SnapshotSink {
    /// Shared instance used by AppModel (sink + start/end) and the Start/Stop intents.
    static let shared = LiveActivityController(profile: { AppModel.shared.settings.engine })

    /// Content older than this is marked stale by the system, and the views show "--".
    static let staleAfter: Duration = .seconds(120)
    /// After the system ends the activity (8 h limit, or the user dismissed it), retry at most this often, foreground only.
    private static let restartRetry: TimeInterval = 60

    private var activity: Activity<PatrolActivityAttributes>?
    private var throttle = ChangeThrottle(
        minInterval: .seconds(5), heartbeat: .seconds(60),
        deltas: [.standard(.coolant): 2, .standard(.voltage): 0.2])
    private let profile: @MainActor () -> EngineProfile
    private var wantsActivity = false
    private var lastSnapshot: VehicleSnapshot?
    private var lastPublished: PatrolActivityAttributes.ContentState?
    private var lastStartAttempt: Date?
    private let log = Logger(subsystem: "PatrolHUD", category: "LiveActivity")

    init(profile: @escaping @MainActor () -> EngineProfile = { .petrol48 }) {
        self.profile = profile
    }

    // MARK: Lifecycle

    /// Starts the activity (or adopts one that is still running from an earlier launch). Safe to call repeatedly.
    func start() {
        wantsActivity = true
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            log.info("Live Activities disabled by the user; skipping")
            return
        }
        if let a = activity, Self.isLive(a) { return }
        if let existing = Activity<PatrolActivityAttributes>.activities.first(where: Self.isLive) {
            activity = existing
            return
        }
        lastStartAttempt = .now
        let snap = lastSnapshot ?? VehicleSnapshot(updated: .now)
        let state = Self.contentState(for: snap, profile: profile())
        do {
            activity = try Activity.request(
                attributes: PatrolActivityAttributes(title: PatrolActivityAttributes.defaultTitle),
                content: Self.content(state),
                pushType: nil)
            lastPublished = state
        } catch {
            log.error("Activity.request failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Ends every Patrol activity immediately (the session is over, so nothing is left to show).
    func end() {
        wantsActivity = false
        activity = nil
        lastPublished = nil
        let finalState = lastSnapshot.map { Self.contentState(for: $0, profile: profile()) }
        for a in Activity<PatrolActivityAttributes>.activities {
            Task {
                await a.end(finalState.map { Self.content($0) }, dismissalPolicy: .immediate)
            }
        }
    }

    // MARK: SnapshotSink

    func publish(_ snapshot: VehicleSnapshot, transitions: [AlertTransition]) {
        lastSnapshot = snapshot
        let now = Date.now

        if let a = activity, !Self.isLive(a) {
            // Ended by the system (8 h) or dismissed by the user.
            activity = nil
            lastPublished = nil
        }
        if activity == nil {
            // Activity.request only works in the foreground, so never restart from the background.
            guard wantsActivity,
                  UIApplication.shared.applicationState == .active,
                  lastStartAttempt.map({ now.timeIntervalSince($0) >= Self.restartRetry }) ?? true
            else { return }
            start()
            return
        }
        guard let activity else { return }

        let state = Self.contentState(for: snapshot, profile: profile())
        // Always consult the throttle so it tracks heartbeat and deltas, even when a structural change wins.
        let throttled = throttle.shouldPublish(snapshot, now: now)
        let structural = PatrolActivityAttributes.ContentState.isStructuralChange(from: lastPublished, to: state)
        guard structural || throttled, state != lastPublished else { return }

        lastPublished = state
        let content = Self.content(state)
        Task {
            await activity.update(content)
        }
    }

    // MARK: Pure helpers

    /// Pure mapping, tested by LiveActivityMappingTests. Only fresh readings; nil stays nil (views show "--").
    static func contentState(for snapshot: VehicleSnapshot, profile: EngineProfile) -> PatrolActivityAttributes.ContentState {
        .make(from: snapshot, profile: profile)
    }

    private static func content(_ s: PatrolActivityAttributes.ContentState) -> ActivityContent<PatrolActivityAttributes.ContentState> {
        ActivityContent(state: s, staleDate: Date.now.addingTimeInterval(staleAfter.timeInterval))
    }

    private static func isLive(_ a: Activity<PatrolActivityAttributes>) -> Bool {
        a.activityState == .active || a.activityState == .stale
    }
}

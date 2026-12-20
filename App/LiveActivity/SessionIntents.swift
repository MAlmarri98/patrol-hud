// SessionIntents.swift (WP7). Start / stop the session from Shortcuts (e.g. "When CarPlay connects").
import AppIntents

struct StartPatrolSessionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Patrol Session"

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        // Gated inside startSession (Consult II mode / diagnostics owning the adapter: no session).
        AppModel.shared.startSession()
        // LiveActivityIntent runs in the app process, so Activity.request is allowed even from the background.
        if AppModel.shared.hasSession { LiveActivityController.shared.start() }
        return .result()
    }
}

struct StopPatrolSessionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Patrol Session"

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.stopSession()
        LiveActivityController.shared.end()
        return .result()
    }
}

struct PatrolShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartPatrolSessionIntent(),
                    phrases: ["Start \(.applicationName) session"],
                    shortTitle: "Start Session",
                    systemImageName: "gauge.with.dots.needle.67percent")
        AppShortcut(intent: StopPatrolSessionIntent(),
                    phrases: ["Stop \(.applicationName) session"],
                    shortTitle: "Stop Session",
                    systemImageName: "stop.circle")
    }
}

// PatrolActivityAttributes.swift (WP7). Live Activity model shared by the app and the widget extension.
import Foundation
import ActivityKit
import PIDDecoding
import VehicleState

struct PatrolActivityAttributes: ActivityAttributes {
    /// Every value is a fresh reading at publish time, or nil (views show "--").
    struct ContentState: Codable, Hashable, Sendable {
        var coolant: Double?
        var voltage: Double?
        var rpmBand: RPMBand?
        var engine: EngineStatus
        /// Highest active alert level.
        var alertLevel: AlertLevel
        /// Short text for the highest active alert, e.g. "Coolant high 113 °C". nil when no alert.
        var alertText: String?
        var connection: ConnectionStatus
        var updated: Date
        /// WP7 addition: per-gauge threshold state, so each arc is tinted by its own alert (DESIGN 12).
        var coolantLevel: AlertLevel = .none
        var voltageLevel: AlertLevel = .none
    }

    /// "PATROL HUD"
    var title: String

    static let defaultTitle = "PATROL HUD"
}

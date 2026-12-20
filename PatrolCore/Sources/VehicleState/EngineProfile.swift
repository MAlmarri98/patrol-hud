// EngineProfile.swift (WP3). Connection/alert enums, RPM bands and engine profiles.
import Foundation
import PIDDecoding
import ELM327

public enum ConnectionStatus: String, Sendable, Codable {
    case demo, disconnected, connecting, connected, polling
}

public enum AlertLevel: Int, Sendable, Codable, Comparable {
    case none, warning, critical

    public static func < (lhs: AlertLevel, rhs: AlertLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum RPMBand: String, Sendable, Codable {
    case idle, cruise, high

    /// nil when rpm is nil (or not a real value). idle: <= idleMaxRPM; high: >= highMinRPM; else cruise.
    public static func classify(_ rpm: Double?, profile: EngineProfile) -> RPMBand? {
        guard let rpm, rpm.isFinite, rpm >= 0 else { return nil }
        if rpm <= profile.idleMaxRPM { return .idle }
        if rpm >= profile.highMinRPM { return .high }
        return .cruise
    }
}

/// User-editable, approximate presets. These are NOT Nissan specifications.
public struct EngineProfile: Sendable, Codable, Equatable {
    public var name: String
    public var gaugeMaxRPM: Double
    public var redlineRPM: Double
    public var idleMaxRPM: Double
    public var highMinRPM: Double

    public init(name: String, gaugeMaxRPM: Double, redlineRPM: Double, idleMaxRPM: Double, highMinRPM: Double) {
        self.name = name
        self.gaugeMaxRPM = gaugeMaxRPM
        self.redlineRPM = redlineRPM
        self.idleMaxRPM = idleMaxRPM
        self.highMinRPM = highMinRPM
    }

    public static let petrol48 = EngineProfile(
        name: "Petrol 4.8 (approx.)", gaugeMaxRPM: 7000, redlineRPM: 6000, idleMaxRPM: 1000, highMinRPM: 4000)
    public static let petrol45 = EngineProfile(
        name: "Petrol 4.5 (approx.)", gaugeMaxRPM: 6500, redlineRPM: 5500, idleMaxRPM: 1000, highMinRPM: 3800)
    public static let diesel30 = EngineProfile(
        name: "Diesel 3.0 (approx.)", gaugeMaxRPM: 5000, redlineRPM: 4200, idleMaxRPM: 900, highMinRPM: 3000)
}

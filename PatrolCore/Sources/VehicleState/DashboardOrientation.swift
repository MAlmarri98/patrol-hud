// DashboardOrientation.swift. The user's screen direction for the Dashboard and the pure rules that turn it into
// an orientation mask and request (PLAN 12.2). No UIKit: the app's OrientationController maps the types.
import Foundation

public enum ScreenSide: String, Codable, Sendable {
    case left, right

    public var opposite: ScreenSide { self == .left ? .right : .left }
}

/// Follows `UIInterfaceOrientation` (not the device orientation, whose left and right are mirrored).
public enum ScreenOrientation: Hashable, Sendable {
    case portrait
    case landscape(ScreenSide)

    public var isLandscape: Bool { self != .portrait }
}

public struct DashboardOrientation: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable, CaseIterable {
        case automatic, upright, sideways
    }

    public var mode: Mode
    /// The landscape side asked for first.
    public var side: ScreenSide
    /// False = both landscapes are allowed.
    public var sideFixed: Bool

    public init(mode: Mode = .automatic, side: ScreenSide = .right, sideFixed: Bool = false) {
        self.mode = mode
        self.side = side
        self.sideFixed = sideFixed
    }

    /// Every field falls back on its own, so one unreadable value never costs the others.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = (try? c.decodeIfPresent(Mode.self, forKey: .mode)) ?? .automatic
        side = (try? c.decodeIfPresent(ScreenSide.self, forKey: .side)) ?? .right
        sideFixed = (try? c.decodeIfPresent(Bool.self, forKey: .sideFixed)) ?? false
    }

    /// Keeps the side, but allows both landscapes again.
    public func choosing(_ mode: Mode) -> Self {
        Self(mode: mode, side: side, sideFixed: false)
    }

    /// Sideways, fixed to the side opposite the one on screen (or opposite `side` when upright or unknown).
    public func turnedRound(from actual: ScreenOrientation?) -> Self {
        var current = side
        if case .landscape(let shown)? = actual { current = shown }
        return Self(mode: .sideways, side: current.opposite, sideFixed: true)
    }
}

public struct OrientationPlan: Equatable, Sendable {
    public var allowed: Set<ScreenOrientation>
    /// nil = ask iOS for nothing.
    public var request: Set<ScreenOrientation>?

    public init(allowed: Set<ScreenOrientation>, request: Set<ScreenOrientation>? = nil) {
        self.allowed = allowed
        self.request = request
    }

    /// - Parameter releasing: a narrower mask was applied and the screen has not yet been handed back to the phone.
    public static func make(_ setting: DashboardOrientation, dashboardActive: Bool, actual: ScreenOrientation,
                            deviceIsSideways: Bool, releasing: Bool) -> OrientationPlan {
        let sideways: Set<ScreenOrientation> = [.landscape(.left), .landscape(.right)]
        switch dashboardActive ? setting.mode : .automatic {
        case .automatic:
            var request: Set<ScreenOrientation>?
            if releasing, actual.isLandscape != deviceIsSideways {
                request = deviceIsSideways ? sideways : [.portrait]
            }
            return OrientationPlan(allowed: sideways.union([.portrait]), request: request)
        case .upright:
            return OrientationPlan(allowed: [.portrait], request: actual.isLandscape ? [.portrait] : nil)
        case .sideways:
            let preferred: Set<ScreenOrientation> = [.landscape(setting.side)]
            if setting.sideFixed {
                return OrientationPlan(allowed: preferred, request: preferred.contains(actual) ? nil : preferred)
            }
            if actual.isLandscape { return OrientationPlan(allowed: sideways) }
            return OrientationPlan(allowed: sideways, request: deviceIsSideways ? sideways : preferred)
        }
    }
}

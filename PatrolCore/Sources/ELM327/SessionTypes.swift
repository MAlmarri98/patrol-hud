// SessionTypes.swift (WP2). Value types used by OBDSession and its consumers.
import Foundation
import PIDDecoding

public struct SessionSettings: Sendable, Codable, Equatable {
    /// The only place the learned protocol is stored. AppModel writes it on `.protocolLearned`.
    public var rememberedProtocol: OBDProtocol?
    public var customPIDs: [CustomPID]
    public var disabledMetrics: Set<MetricID>

    /// Not persisted; set by the app from the vehicle protocol. Tried first (ATSP n) only when nothing is
    /// remembered; a failed hint falls back to the normal ATSP0 negotiation.
    public var preferredProtocol: OBDProtocol?

    public init(rememberedProtocol: OBDProtocol? = nil, customPIDs: [CustomPID] = [],
                disabledMetrics: Set<MetricID> = [], preferredProtocol: OBDProtocol? = nil) {
        self.rememberedProtocol = rememberedProtocol
        self.customPIDs = customPIDs
        self.disabledMetrics = disabledMetrics
        self.preferredProtocol = preferredProtocol
    }

    private enum CodingKeys: String, CodingKey {
        case rememberedProtocol, customPIDs, disabledMetrics
    }

    /// The protocol the first negotiation attempt starts with: the one that worked this session, else the
    /// remembered one (unless forgotten), else the preferred hint. nil = plain ATSP0 auto.
    public func initialProtocol(current: OBDProtocol?, rememberedForgotten: Bool) -> OBDProtocol? {
        if rememberedForgotten { return nil }
        if let current { return current }
        if let r = rememberedProtocol, r != .auto { return r }
        if let p = preferredProtocol, p != .auto { return p }
        return rememberedProtocol
    }
}

public enum SessionEvent: Sendable {
    case state(SessionState)
    case sample(Sample)
    case unsupported(MetricKey)
    case diagnostics(Diagnostics)
    case protocolLearned(OBDProtocol)
    case log(LogEntry)
}

public enum SessionState: Sendable, Equatable {
    case idle
    case connecting
    case initializing(String)
    case negotiating(OBDProtocol?)
    case discovering
    case polling
    case waitingForECU(retryIn: Duration)
    case reconnecting(attempt: Int, retryIn: Duration)
    case unavailable(TransportUnavailable)
}

public enum SessionError: Error, Sendable, Equatable {
    case notReady, rejected(RawRejection), elm(ELMError), noData
}

public struct Diagnostics: Sendable, Equatable {
    public var adapterName: String?
    public var elmVersion: String?
    public var protocolDescription: String?
    public var voltageSource: VoltageSource
    public var totalRateHz: Double
    public var rateHz: [MetricKey: Double]
    public var supported: SupportedPIDs
    public var timeouts: Int
    public var noData: Int
    public var lastError: String?

    public init(adapterName: String? = nil, elmVersion: String? = nil, protocolDescription: String? = nil,
                voltageSource: VoltageSource = .none, totalRateHz: Double = 0, rateHz: [MetricKey: Double] = [:],
                supported: SupportedPIDs = SupportedPIDs(), timeouts: Int = 0, noData: Int = 0,
                lastError: String? = nil) {
        self.adapterName = adapterName
        self.elmVersion = elmVersion
        self.protocolDescription = protocolDescription
        self.voltageSource = voltageSource
        self.totalRateHz = totalRateHz
        self.rateHz = rateHz
        self.supported = supported
        self.timeouts = timeouts
        self.noData = noData
        self.lastError = lastError
    }
}

public enum VoltageSource: Sendable, Equatable {
    case pid0142, atrv, none
}

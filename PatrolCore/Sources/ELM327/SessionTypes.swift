// SessionTypes.swift (WP2). Value types used by OBDSession and its consumers.
import Foundation
import PIDDecoding

public struct SessionSettings: Sendable, Codable, Equatable {
    /// The only place the learned protocol is stored. AppModel writes it on `.protocolLearned`.
    public var rememberedProtocol: OBDProtocol?
    public var customPIDs: [CustomPID]
    public var disabledMetrics: Set<MetricID>

    public init(rememberedProtocol: OBDProtocol? = nil, customPIDs: [CustomPID] = [],
                disabledMetrics: Set<MetricID> = []) {
        self.rememberedProtocol = rememberedProtocol
        self.customPIDs = customPIDs
        self.disabledMetrics = disabledMetrics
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

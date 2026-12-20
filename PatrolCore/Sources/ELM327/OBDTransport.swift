// OBDTransport.swift (WP2). Transport contract, implemented by BLETransport (app) and SimulatedELM327.
import Foundation
import PIDDecoding

/// Implementers expose `states` / `inbound` as `nonisolated let` streams (actors) or immutable lets (classes).
public protocol OBDTransport: Sendable {
    /// Created once per instance; single consumer = OBDSession.
    var states: AsyncStream<TransportState> { get }
    /// Arbitrary chunking (BLE notifications).
    var inbound: AsyncStream<[UInt8]> { get }
    /// Returns when writable; may wait indefinitely for the device (BLE pending connect); cancellable.
    func open() async throws(TransportError)
    func close() async
    /// The transport handles MTU chunking.
    func send(_ bytes: [UInt8]) async throws(TransportError)
}

public enum TransportState: Sendable, Equatable {
    case idle
    case connecting
    case connected(name: String)
    case disconnected(reason: String?)
    case unavailable(TransportUnavailable)
}

public enum TransportUnavailable: Sendable, Equatable {
    case bluetoothOff, unauthorized, unsupported, noAdapterSelected
}

public enum TransportError: Error, Sendable, Equatable {
    case notConnected
    case unavailable(TransportUnavailable)
    case noSerialCharacteristic
    case writeFailed(String)
    case cancelled
}

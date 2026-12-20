// NegotiationMachine.swift (WP2). Pure, synchronous protocol negotiation (PLAN 3.2 sequence).
import Foundation
import PIDDecoding

public struct NegotiationMachine: Sendable {
    public enum Step: Sendable, Equatable {
        case send(String, timeout: Duration)
        case succeeded(OBDProtocol)
        case failed(reason: String)
    }

    private enum Stage: Sendable, Equatable {
        case initCommand(Int)
        case setRemembered
        case probeRemembered
        case setAuto
        case probeAuto
        case readProtocol
        case fallbackSet(Int)
        case fallbackProbe(Int)
        case done
    }

    static let initCommands = ["ATZ", "ATE0", "ATL0", "ATS0", "ATH0"]
    static let shortTimeout: Duration = .seconds(2)
    static let resetTimeout: Duration = .milliseconds(1500)

    /// Fallback protocols (3-9) that answered 0100 with a valid but all-zero bitmap. They are NOT working
    /// protocols; the session may probe them directly when nothing better is found.
    public private(set) var emptyBitmapProtocols: [OBDProtocol] = []

    private let remembered: OBDProtocol?
    private var useRemembered: Bool
    private var stage: Stage = .initCommand(0)

    public init(remembered: OBDProtocol?) {
        self.remembered = remembered
        if let remembered, remembered != .auto {
            useRemembered = true
        } else {
            useRemembered = false
        }
    }

    public mutating func start() -> Step {
        stage = .initCommand(0)
        return initStep(0)
    }

    private func initStep(_ index: Int) -> Step {
        .send(Self.initCommands[index], timeout: index == 0 ? Self.resetTimeout : Self.shortTimeout)
    }

    /// A protocol only works when 0100 returns a NONZERO supported-PID bitmap.
    private static func isPositive(_ response: ELMResponse) -> Bool {
        guard case .data(let lines) = response else { return false }
        return lines.contains { $0.count >= 6 && $0[0] == 0x41 && $0[1] == 0x00 && $0[2..<6].contains { $0 != 0 } }
    }

    /// 0100 answered, but with an all-zero bitmap.
    private static func isEmptyBitmap(_ response: ELMResponse) -> Bool {
        guard case .data(let lines) = response, !isPositive(response) else { return false }
        return lines.contains { $0.count >= 2 && $0[0] == 0x41 && $0[1] == 0x00 }
    }

    public mutating func next(after result: Result<ELMResponse, ELMError>) -> Step {
        // Fatal link problems end negotiation immediately.
        var response: ELMResponse?
        switch result {
        case .success(let r):
            response = r
        case .failure(let error):
            switch error {
            case .disconnected, .transport:
                stage = .done
                return .failed(reason: "link lost: \(error)")
            case .timeout, .stoppedTwice:
                response = nil
            }
        }

        switch stage {
        case .done:
            return .failed(reason: "negotiation finished")

        case .initCommand(let index):
            // ATZ answers with the version string, not OK, and may time out while the chip reboots: tolerate it.
            // Every other init command must answer OK.
            if index == 0 {
                if let response, case .error(_) = response {
                    stage = .done
                    return .failed(reason: "adapter did not answer ATZ")
                }
            } else if response != .ok {
                stage = .done
                return .failed(reason: "adapter did not answer \(Self.initCommands[index])")
            }
            if index + 1 < Self.initCommands.count {
                stage = .initCommand(index + 1)
                return initStep(index + 1)
            }
            if useRemembered, let remembered {
                stage = .setRemembered
                return .send("ATSP\(remembered.rawValue)", timeout: Self.shortTimeout)
            }
            stage = .setAuto
            return .send("ATSP0", timeout: Self.shortTimeout)

        case .setRemembered:
            guard response == .ok, let remembered else { return restartFull() }
            stage = .probeRemembered
            return .send("0100", timeout: remembered.initTimeout)

        case .probeRemembered:
            if let response, Self.isPositive(response), let remembered {
                stage = .done
                return .succeeded(remembered)
            }
            return restartFull()

        case .setAuto:
            guard response == .ok else {
                stage = .done
                return .failed(reason: "adapter rejected ATSP0")
            }
            stage = .probeAuto
            return .send("0100", timeout: OBDProtocol.auto.initTimeout)

        case .probeAuto:
            if let response, Self.isPositive(response) {
                stage = .readProtocol
                return .send("ATDPN", timeout: Self.shortTimeout)
            }
            return fallback(from: 3)

        case .readProtocol:
            stage = .done
            if let response, case .text(let text) = response, let parsed = OBDProtocol(atdpn: text) {
                return .succeeded(parsed)
            }
            return .succeeded(.auto)

        case .fallbackSet(let n):
            guard response == .ok, let proto = OBDProtocol(rawValue: n) else { return fallback(from: n + 1) }
            stage = .fallbackProbe(n)
            return .send("0100", timeout: proto.initTimeout)

        case .fallbackProbe(let n):
            if let response, Self.isPositive(response), let proto = OBDProtocol(rawValue: n) {
                stage = .done
                return .succeeded(proto)
            }
            if let response, Self.isEmptyBitmap(response), let proto = OBDProtocol(rawValue: n) {
                emptyBitmapProtocols.append(proto)
            }
            return fallback(from: n + 1)
        }
    }

    private mutating func restartFull() -> Step {
        useRemembered = false
        stage = .initCommand(0)
        return initStep(0)
    }

    private mutating func fallback(from n: Int) -> Step {
        guard n <= 9 else {
            stage = .done
            return .failed(reason: "no protocol answered 0100")
        }
        stage = .fallbackSet(n)
        return .send("ATSP\(n)", timeout: Self.shortTimeout)
    }
}

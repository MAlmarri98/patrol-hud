// ClearDTCGuard.swift (WP2). Mode 04 is only allowed with the engine verified OFF.
import Foundation
import PIDDecoding

public enum ClearDTCError: Error, Sendable, Equatable {
    case engineRunning, engineStateUnknown, notConfirmed, failed(String)
}

/// Engine verified OFF = an rpm sample < 2 s old (proves the ECU responds) with value < 100.
/// nil, old or non-rpm sample -> .engineStateUnknown; >= 100 -> .engineRunning; !confirmed -> .notConfirmed.
/// Engine state is checked before the confirmation flag.
public enum ClearDTCGuard {
    public static let maxSampleAge: TimeInterval = 2
    public static let engineOffBelowRPM: Double = 100

    public static func check(lastRPM: Sample?, confirmed: Bool, now: Date) -> Result<Void, ClearDTCError> {
        guard let sample = lastRPM, sample.key == .standard(.rpm),
              now.timeIntervalSince(sample.date) < maxSampleAge else {
            return .failure(.engineStateUnknown)
        }
        guard sample.value < engineOffBelowRPM else { return .failure(.engineRunning) }
        guard confirmed else { return .failure(.notConfirmed) }
        return .success(())
    }
}

// OverpassClient.swift. Server failover for the Overpass lookup (Foundation only, fetch is injected).
// Servers are tried in order, the last one that worked first (sticky). Each server has its own backoff;
// the global 10 s minimum interval after a success stays.
import Foundation

public enum OverpassFetchError: Error, Sendable, Equatable {
    case http(Int)
    case timeout
    case offline
    case invalidResponse(String)
    case failed(String)

    public var outcome: OverpassOutcome {
        switch self {
        case .http(let c): return .http(c)
        case .timeout: return .timeout
        case .offline: return .offline
        case .invalidResponse: return .invalidResponse
        case .failed(let m): return .failed(m)
        }
    }

    public var text: String {
        if case .invalidResponse(let why) = self { return "invalid response (\(why))" }
        return outcome.text
    }
}

public struct OverpassServerError: Sendable, Equatable {
    public var host: String
    public var message: String
    public init(host: String, message: String) { self.host = host; self.message = message }
}

public struct OverpassClientResult: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case data(Data, serverHost: String)
        case failed(OverpassOutcome)
        /// Nothing was sent: global interval or every server is in backoff.
        case throttled
    }
    public var kind: Kind
    /// Last known error per server (cleared when that server answers), in server order.
    public var errors: [OverpassServerError]
    /// Earliest time another network request is allowed.
    public var nextRetry: Date?
}

public actor OverpassClient {
    public static let defaultServers: [URL] = [
        "https://overpass-api.de/api/interpreter",
        "https://overpass.private.coffee/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter",
        "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
    ].compactMap { URL(string: $0) }

    /// Returns the response body and HTTP status, or throws (`OverpassFetchError` preferred).
    public typealias Fetch = @Sendable (_ server: URL, _ body: Data) async throws -> (Data, Int)

    private let servers: [URL]
    private let fetch: Fetch
    private let clock: @Sendable () -> Date
    private var preferred = 0
    private var perServer: [RequestThrottle]
    private var lastError: [String?]
    private var global: RequestThrottle

    public init(servers: [URL] = OverpassClient.defaultServers, minInterval: TimeInterval = 10,
                clock: @escaping @Sendable () -> Date = { Date() }, fetch: @escaping Fetch) {
        self.servers = servers
        self.fetch = fetch
        self.clock = clock
        perServer = Array(repeating: RequestThrottle(minInterval: minInterval), count: servers.count)
        lastError = Array(repeating: nil, count: servers.count)
        global = RequestThrottle(minInterval: minInterval)
    }

    public var preferredHost: String? { servers.indices.contains(preferred) ? host(preferred) : nil }

    private func host(_ i: Int) -> String { servers[i].host ?? servers[i].absoluteString }

    private func errorList() -> [OverpassServerError] {
        servers.indices.compactMap { i in lastError[i].map { OverpassServerError(host: host(i), message: $0) } }
    }

    private func earliestServerRetry() -> Date? {
        perServer.compactMap { $0.nextAllowed }.min()
    }

    public func request(body: Data) async -> OverpassClientResult {
        var now = clock()
        guard !servers.isEmpty else {
            return OverpassClientResult(kind: .failed(.failed("no servers")), errors: [], nextRetry: nil)
        }
        guard global.canRequest(now: now) else {
            return OverpassClientResult(kind: .throttled, errors: errorList(), nextRetry: global.nextAllowed)
        }
        let order = [preferred] + servers.indices.filter { $0 != preferred }
        var attempted = false
        var lastOutcome: OverpassOutcome = .failed("unknown")
        for idx in order {
            now = clock()
            guard perServer[idx].canRequest(now: now) else { continue }
            attempted = true
            do {
                let (data, status) = try await fetch(servers[idx], body)
                guard (200..<300).contains(status) else { throw OverpassFetchError.http(status) }
                if let why = OverpassCodec.validationFailure(data) { throw OverpassFetchError.invalidResponse(why) }
                now = clock()
                perServer[idx].recordSuccess(now: now)
                global.recordSuccess(now: now)
                lastError[idx] = nil
                preferred = idx
                return OverpassClientResult(kind: .data(data, serverHost: host(idx)), errors: errorList(),
                                            nextRetry: global.nextAllowed)
            } catch {
                if Task.isCancelled {
                    return OverpassClientResult(kind: .failed(.failed("cancelled")), errors: errorList(), nextRetry: nil)
                }
                let fe = (error as? OverpassFetchError) ?? .failed("error")
                lastOutcome = fe.outcome
                lastError[idx] = fe.text
                perServer[idx].recordFailure(now: clock())
                if fe == .offline { break } // no point asking the other servers
            }
        }
        if !attempted {
            return OverpassClientResult(kind: .throttled, errors: errorList(), nextRetry: earliestServerRetry())
        }
        return OverpassClientResult(kind: .failed(lastOutcome), errors: errorList(), nextRetry: earliestServerRetry())
    }
}

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The only network seam. Tests inject a fake; the app uses `URLSessionTransport`.
public protocol HTTPTransport: Sendable {
    /// Returns the body and HTTP status code.
    func get(_ url: URL) async throws -> (Data, Int)
}

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession
    private let timeout: TimeInterval

    public init(session: URLSession = .shared, timeout: TimeInterval = 10) {
        self.session = session
        self.timeout = timeout
    }

    public func get(_ url: URL) async throws -> (Data, Int) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

public enum RushAPIError: Error, Equatable, Sendable {
    /// Non-200 response. `code` is the API's `error` value, e.g. "unknown_station".
    case http(status: Int, code: String?)
    /// 200 response whose body did not match the contract.
    case decoding(String)
    case invalidURL
}

/// Typed client for docs/API.md.
public struct RushAPI: Sendable {
    public static let productionURL = URL(string: "https://rushsd-api.rushsd.workers.dev")!

    public let baseURL: URL
    private let transport: any HTTPTransport

    public init(baseURL: URL = RushAPI.productionURL, transport: any HTTPTransport = URLSessionTransport()) {
        self.baseURL = baseURL
        self.transport = transport
    }

    public func stations() async throws -> StationsResponse {
        try await get("/v1/stations")
    }

    public func stops() async throws -> [Stop] {
        let r: StopsResponse = try await get("/v1/stops")
        return r.stops
    }

    /// Both directions for a station. `limit` is per direction, clamped to 1...10.
    public func stationArrivals(stationId: String, limit: Int = 3) async throws -> StationArrivals {
        try await get("/v1/station-arrivals", [
            URLQueryItem(name: "station", value: stationId),
            URLQueryItem(name: "limit", value: String(Self.clampLimit(limit))),
        ])
    }

    public func arrivals(stopId: String, limit: Int = 5) async throws -> ArrivalsResponse {
        try await get("/v1/arrivals", [
            URLQueryItem(name: "stop", value: stopId),
            URLQueryItem(name: "limit", value: String(Self.clampLimit(limit))),
        ])
    }

    public func alerts() async throws -> [ServiceAlert] {
        let r: AlertsResponse = try await get("/v1/alerts")
        return r.alerts
    }

    public func health() async throws -> Health {
        try await get("/health")
    }

    static func clampLimit(_ n: Int) -> Int { min(max(n, 1), 10) }

    func url(_ path: String, _ query: [URLQueryItem] = []) throws -> URL {
        guard var c = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { throw RushAPIError.invalidURL }
        let prefix = c.path.hasSuffix("/") ? String(c.path.dropLast()) : c.path
        c.path = prefix + path
        c.queryItems = query.isEmpty ? nil : query
        guard let url = c.url else { throw RushAPIError.invalidURL }
        return url
    }

    private func get<T: Decodable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> T {
        let (data, status) = try await transport.get(try url(path, query))
        guard status == 200 else {
            let body = try? RushJSON.decoder.decode(APIErrorBody.self, from: data)
            throw RushAPIError.http(status: status, code: body?.error)
        }
        do {
            return try RushJSON.decoder.decode(T.self, from: data)
        } catch {
            throw RushAPIError.decoding(String(describing: error))
        }
    }
}

import Foundation
import XCTest
@testable import RushSDKit

enum Fixture {
    static func data(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"),
                                "missing fixture \(name)")
        return try Data(contentsOf: url)
    }

    static func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        try RushJSON.decoder.decode(T.self, from: data(name))
    }
}

/// Returns canned responses and records requested URLs.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _urls: [URL] = []
    let body: Data
    let status: Int

    init(body: Data, status: Int = 200) {
        self.body = body
        self.status = status
    }

    var urls: [URL] {
        lock.withLock { _urls }
    }

    func get(_ url: URL) async throws -> (Data, Int) {
        lock.withLock { _urls.append(url) }
        return (body, status)
    }
}

/// Wed 2026-12-16 07:50:00 PST, the `generatedAt` of the schedule fixtures.
let wed0750 = Date(timeIntervalSince1970: 1_797_436_200)

func at(_ seconds: Int) -> Date { wed0750.addingTimeInterval(TimeInterval(seconds)) }

/// Serves a fixture per path ("/v1/stations" -> body); unknown paths are 404; `failing` paths throw.
final class RoutingTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var routes: [String: (Data, Int)]
    private var failing: Set<String> = []
    private var _paths: [String] = []

    init(_ routes: [String: (Data, Int)]) {
        self.routes = routes
    }

    /// Real API fixtures: stations, stops, Central Campus and UTC arrivals, alerts.
    static func standard() throws -> RoutingTransport {
        RoutingTransport([
            "/v1/stations": (try Fixture.data("stations.json"), 200),
            "/v1/stops": (try Fixture.data("stops.json"), 200),
            "/v1/station-arrivals?central-campus": (try Fixture.data("station-arrivals-schedule.json"), 200),
            "/v1/station-arrivals?utc": (try Fixture.data("station-arrivals-utc.json"), 200),
            "/v1/alerts": (try Fixture.data("alerts.json"), 200),
        ])
    }

    var paths: [String] { lock.withLock { _paths } }
    func fail(_ key: String) { lock.withLock { _ = failing.insert(key) } }
    func heal(_ key: String) { lock.withLock { _ = failing.remove(key) } }

    func get(_ url: URL) async throws -> (Data, Int) {
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let station = comps?.queryItems?.first { $0.name == "station" }?.value
        let key = station.map { "\(url.path)?\($0)" } ?? url.path
        let (route, isFailing): ((Data, Int)?, Bool) = lock.withLock {
            _paths.append(key)
            return (routes[key], failing.contains(key))
        }
        if isFailing { throw URLError(.notConnectedToInternet) }
        return route ?? (Data(#"{"error":"not_found"}"#.utf8), 404)
    }
}

func freshDefaults() -> UserDefaults {
    let suite = "rushsd.tests.\(UUID().uuidString)"
    let d = UserDefaults(suiteName: suite)!
    d.removePersistentDomain(forName: suite)
    return d
}

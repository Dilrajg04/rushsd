import XCTest
@testable import RushSDKit

final class APIClientTests: XCTestCase {
    func testStationArrivalsRequestAndDecode() async throws {
        let t = FakeTransport(body: try Fixture.data("station-arrivals-schedule.json"))
        let api = RushAPI(baseURL: URL(string: "https://api.test")!, transport: t)
        let r = try await api.stationArrivals(stationId: "central-campus", limit: 3)
        XCTAssertEqual(r.stationName, "UCSD Central Campus")
        XCTAssertEqual(t.urls.first?.absoluteString, "https://api.test/v1/station-arrivals?station=central-campus&limit=3")
    }

    func testLimitIsClamped() async throws {
        let t = FakeTransport(body: try Fixture.data("station-arrivals-schedule.json"))
        let api = RushAPI(baseURL: URL(string: "https://api.test")!, transport: t)
        _ = try await api.stationArrivals(stationId: "x", limit: 0)
        _ = try await api.stationArrivals(stationId: "x", limit: 50)
        XCTAssertEqual(t.urls.map(\.query), ["station=x&limit=1", "station=x&limit=10"])
    }

    func testBaseURLWithPathAndTrailingSlash() throws {
        let api = RushAPI(baseURL: URL(string: "https://api.test/prefix/")!, transport: FakeTransport(body: Data()))
        XCTAssertEqual(try api.url("/health").absoluteString, "https://api.test/prefix/health")
    }

    func testHTTPErrorCarriesAPICode() async throws {
        let t = FakeTransport(body: try Fixture.data("error-unknown-station.json"), status: 400)
        let api = RushAPI(baseURL: URL(string: "https://api.test")!, transport: t)
        do {
            _ = try await api.stationArrivals(stationId: "nope")
            XCTFail("expected an error")
        } catch let e as RushAPIError {
            XCTAssertEqual(e, .http(status: 400, code: "unknown_station"))
        }
    }

    func testServerErrorWithoutBody() async throws {
        let api = RushAPI(baseURL: URL(string: "https://api.test")!, transport: FakeTransport(body: Data("oops".utf8), status: 503))
        do {
            _ = try await api.health()
            XCTFail("expected an error")
        } catch let e as RushAPIError {
            XCTAssertEqual(e, .http(status: 503, code: nil))
        }
    }

    func testContractMismatchIsDecodingError() async throws {
        let api = RushAPI(baseURL: URL(string: "https://api.test")!, transport: FakeTransport(body: Data(#"{"ok":true}"#.utf8)))
        do {
            _ = try await api.health()
            XCTFail("expected an error")
        } catch let e as RushAPIError {
            guard case .decoding = e else { return XCTFail("wrong error \(e)") }
        }
    }

    func testAlertsAndStopsUnwrapLists() async throws {
        let a = RushAPI(baseURL: URL(string: "https://api.test")!, transport: FakeTransport(body: try Fixture.data("alerts.json")))
        let alerts = try await a.alerts()
        XCTAssertFalse(alerts.isEmpty)
        let s = RushAPI(baseURL: URL(string: "https://api.test")!, transport: FakeTransport(body: try Fixture.data("stops.json")))
        let stops = try await s.stops()
        XCTAssertEqual(stops.count, 11)
    }
}

import XCTest
@testable import RushSDKit

/// Fixtures are real Worker responses (backend/test/contract.test.ts).
final class ContractTests: XCTestCase {
    func testStations() throws {
        let r = try Fixture.decode(StationsResponse.self, "stations.json")
        XCTAssertEqual(r.defaultStationId, "central-campus")
        XCTAssertEqual(r.stations.map(\.id),
                       ["utc", "executive-drive", "ucsd-health", "central-campus", "va-medical-center", "nobel-drive"])
        XCTAssertNil(r.stations[0].north)
        let central = try XCTUnwrap(r.stations.first { $0.id == "central-campus" })
        XCTAssertEqual(central.platform(.north), Platform(stopId: "77782", label: "To UTC"))
        XCTAssertEqual(central.platform(.south), Platform(stopId: "77781", label: "To Downtown"))
    }

    func testStops() throws {
        let r = try Fixture.decode(StopsResponse.self, "stops.json")
        XCTAssertEqual(r.stops.count, 11)
        XCTAssertNotNil(r.stops.first?.coordinate)
    }

    func testScheduleStationArrivals() throws {
        let r = try Fixture.decode(StationArrivals.self, "station-arrivals-schedule.json")
        XCTAssertEqual(r.stationId, "central-campus")
        XCTAssertEqual(r.generatedAt, wed0750)
        XCTAssertEqual(r.source, .schedule)
        XCTAssertNil(r.feedTimestamp)
        let north = try XCTUnwrap(r.north)
        XCTAssertEqual(north.stopId, "77782")
        XCTAssertEqual(north.arrivals.count, 4)
        XCTAssertEqual(north.arrivals.first?.arrivalTime, at(60))
        XCTAssertTrue(north.arrivals.allSatisfy { $0.headsign == "UTC" && $0.source == .schedule && $0.delaySeconds == nil })
        XCTAssertEqual(r.south?.arrivals.first?.headsign, "San Ysidro")
    }

    func testTerminalStationHasNoNorthPlatform() throws {
        let r = try Fixture.decode(StationArrivals.self, "station-arrivals-utc.json")
        XCTAssertNil(r.north)
        XCTAssertNotNil(r.south)
    }

    func testLiveStationArrivals() throws {
        let r = try Fixture.decode(StationArrivals.self, "station-arrivals-live.json")
        XCTAssertEqual(r.source, .live)
        XCTAssertNotNil(r.feedTimestamp)
        let all = (r.north?.arrivals ?? []) + (r.south?.arrivals ?? [])
        XCTAssertTrue(all.contains { $0.isLive && $0.delaySeconds != nil })
        XCTAssertTrue(all.contains { !$0.isLive }, "live responses can still contain scheduled trips")
    }

    func testArrivalsAlertsHealthAndErrors() throws {
        XCTAssertEqual(try Fixture.decode(ArrivalsResponse.self, "arrivals-live.json").source, .live)
        let alerts = try Fixture.decode(AlertsResponse.self, "alerts.json").alerts
        XCTAssertFalse(alerts.isEmpty)
        XCTAssertTrue(alerts.allSatisfy { !$0.header.isEmpty })
        let schedHealth = try Fixture.decode(Health.self, "health-schedule.json")
        XCTAssertNil(schedHealth.feedAgeSeconds)
        XCTAssertEqual(schedHealth.feedError, "not configured")
        XCTAssertNil(try Fixture.decode(Health.self, "health-live.json").feedError)
        XCTAssertEqual(try Fixture.decode(Health.self, "health-live.json").source, .live)
        XCTAssertEqual(try Fixture.decode(APIErrorBody.self, "error-unknown-station.json").error, "unknown_station")
    }
}

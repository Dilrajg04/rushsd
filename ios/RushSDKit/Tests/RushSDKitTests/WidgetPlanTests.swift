import XCTest
@testable import RushSDKit

/// Uses the Central Campus schedule fixture described in BoardTests (generated 07:50).
final class WidgetPlanTests: XCTestCase {
    let settings = RiderSettings()

    private func fixture() throws -> StationArrivals {
        try Fixture.decode(StationArrivals.self, "station-arrivals-schedule.json")
    }

    private func liveData(minutes: [Int]) -> StationArrivals {
        StationArrivals(
            stationId: "x", stationName: "X", generatedAt: wed0750, source: .live,
            north: PlatformArrivals(stopId: "1", label: "To UTC", arrivals: minutes.map {
                Arrival(tripId: "t\($0)", arrivalTime: at($0 * 60), headsign: "UTC", source: .live)
            }),
            south: nil)
    }

    func testBoardsAreOrderedAndNeverShowAPassedTrolley() throws {
        let plan = WidgetPlan.make(try fixture(), settings: settings, now: wed0750, refreshAt: at(900))
        let dates = plan.boards.map(\.date)
        XCTAssertEqual(dates.first, wed0750)
        XCTAssertEqual(dates, Array(Set(dates)).sorted())

        // Each board stays up until the next one: its trolleys must still be ahead for all that time.
        for (board, nextDate) in zip(plan.boards, dates.dropFirst()) {
            for row in [board.snapshot?.north, board.snapshot?.south].compactMap({ $0 }) {
                if let next = row.next { XCTAssertGreaterThan(next.arrivalTime, nextDate) }
            }
        }
        XCTAssertNil(plan.boards.last?.snapshot?.north?.next)
        XCTAssertNil(plan.boards.last?.snapshot?.south?.next)
    }

    func testLiveDotsExpireWithTheData() throws {
        let plan = WidgetPlan.make(liveData(minutes: [60, 75]), settings: settings, now: wed0750, refreshAt: at(900))
        let first = try XCTUnwrap(plan.boards.first)
        XCTAssertTrue(first.isLive(try XCTUnwrap(first.snapshot?.north?.next)))
        let expired = try XCTUnwrap(plan.boards.first { $0.date == at(20 * 60) })
        XCTAssertFalse(expired.isLive(try XCTUnwrap(expired.snapshot?.north?.next)))
    }

    func testWalkAndLabelsComeFromSettings() throws {
        let custom = RiderSettings(southLabel: "Groceries", walkMinutes: 12, displayMode: .clock)
        let board = try XCTUnwrap(WidgetPlan.make(try fixture(), settings: custom, now: wed0750, refreshAt: at(900)).boards.first)
        XCTAssertEqual(board.snapshot?.south?.label, "Groceries")
        XCTAssertEqual(board.snapshot?.south?.next?.arrivalTime, at(19 * 60))
        XCTAssertEqual(board.mode, .clock)
    }

    func testLoaderFetchesAndSchedulesARefresh() async throws {
        let transport = try RoutingTransport.standard()
        let plan = await loader(transport, freshDefaults()).plan(settings: settings, now: wed0750)
        XCTAssertEqual(plan.refreshAt, at(15 * 60))
        XCTAssertEqual(plan.boards.first?.snapshot?.stationName, "UCSD Central Campus")
        XCTAssertEqual(plan.boards.first?.alert, "Blue Line delays")
    }

    func testAlertsFailureDoesNotBreakTheBoard() async throws {
        let transport = try RoutingTransport.standard()
        transport.fail("/v1/alerts")
        let plan = await loader(transport, freshDefaults()).plan(settings: settings, now: wed0750)
        XCTAssertNotNil(plan.boards.first?.snapshot)
        XCTAssertNil(plan.boards.first?.alert)
    }

    func testOfflineUsesSavedTimesForTheSameStationOnly() async throws {
        let transport = try RoutingTransport.standard()
        let cache = freshDefaults()
        _ = await loader(transport, cache).plan(settings: settings, now: wed0750)
        transport.fail("/v1/station-arrivals?central-campus")
        transport.fail("/v1/station-arrivals?utc")

        let saved = await loader(transport, cache).plan(settings: settings, now: at(60))
        XCTAssertNotNil(saved.boards.first?.snapshot)
        XCTAssertEqual(saved.refreshAt, at(60 + 5 * 60))

        let other = await loader(transport, cache).plan(settings: RiderSettings(stationId: "utc"), now: at(60))
        XCTAssertNil(other.boards.first?.snapshot)
    }

    func testExpiredSavedTimesAreUnavailable() async throws {
        let transport = try RoutingTransport.standard()
        let cache = freshDefaults()
        _ = await loader(transport, cache).plan(settings: settings, now: wed0750)
        transport.fail("/v1/station-arrivals?central-campus")
        let plan = await loader(transport, cache).plan(settings: settings, now: at(24 * 3600))
        XCTAssertEqual(plan, WidgetPlan.unavailable(settings: settings, now: at(24 * 3600)))
    }

    func testSampleShowsBothStates() {
        let sample = WidgetBoard.sample(now: wed0750)
        XCTAssertEqual(sample.snapshot?.north?.state, .plain)
        XCTAssertEqual(sample.snapshot?.south?.state, .goNow)
        XCTAssertEqual(sample.snapshot?.north?.following.count, 3)
    }

    func testWidgetStationsMatchTheAPI() throws {
        let api = try Fixture.decode(StationsResponse.self, "stations.json")
        XCTAssertEqual(CampusStation.allCases.map(\.rawValue), api.stations.map(\.id))
    }

    private func loader(_ transport: RoutingTransport, _ cache: UserDefaults) -> WidgetLoader {
        WidgetLoader(api: RushAPI(baseURL: URL(string: "https://api.test")!, transport: transport), cache: cache)
    }
}

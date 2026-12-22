import XCTest
@testable import RushSDKit

final class RushStoreTests: XCTestCase {
    @MainActor
    private func makeStore(_ t: RoutingTransport, defaults: UserDefaults = freshDefaults(),
                           now: Date = wed0750) -> RushStore {
        RushStore(api: RushAPI(baseURL: URL(string: "https://api.test")!, transport: t), defaults: defaults, clock: { now })
    }

    @MainActor
    func testFirstLaunchDefaultsToCentralCampusAndRefreshes() async throws {
        let t = try RoutingTransport.standard()
        let store = makeStore(t)
        XCTAssertNil(store.snapshot(at: wed0750), "nothing to show before the first refresh")
        XCTAssertTrue(store.isStale(at: wed0750))

        await store.loadStations()
        await store.refresh()

        XCTAssertEqual(store.currentStation?.id, "central-campus")
        XCTAssertEqual(store.stationName, "UCSD Central Campus")
        XCTAssertEqual(store.lastUpdated, wed0750)
        XCTAssertNil(store.lastError)
        XCTAssertFalse(store.alerts.isEmpty)
        let snap = try XCTUnwrap(store.snapshot(at: wed0750))
        XCTAssertEqual(snap.south?.state, .goNow, "07:54 southbound, 5 min walk")
        XCTAssertTrue(t.paths.contains("/v1/station-arrivals?central-campus"))
    }

    @MainActor
    func testFailedRefreshKeepsLastGoodData() async throws {
        let t = try RoutingTransport.standard()
        let store = makeStore(t)
        await store.refresh()
        let before = store.arrivals
        t.fail("/v1/station-arrivals?central-campus")
        await store.refresh()
        XCTAssertEqual(store.arrivals, before)
        XCTAssertEqual(store.lastError, "You're offline. Showing the last times we have.")
        t.heal("/v1/station-arrivals?central-campus")
        await store.refresh()
        XCTAssertNil(store.lastError)
    }

    @MainActor
    func testSelectingAStationPersistsAndLoadsIt() async throws {
        let t = try RoutingTransport.standard()
        let defaults = freshDefaults()
        let store = makeStore(t, defaults: defaults)
        await store.loadStations()
        await store.refresh()
        await store.selectStation("utc")

        XCTAssertEqual(store.settings.stationId, "utc")
        XCTAssertEqual(store.arrivals?.stationId, "utc")
        XCTAssertNil(store.snapshot(at: wed0750)?.north, "UTC has no northbound platform")
        XCTAssertEqual(SettingsStore(defaults: defaults).load().stationId, "utc", "survives relaunch")
    }

    @MainActor
    func testCachedArrivalsShowImmediatelyOnRelaunch() async throws {
        let defaults = freshDefaults()
        let first = makeStore(try RoutingTransport.standard(), defaults: defaults)
        await first.refresh()

        let offline = RoutingTransport([:])
        let relaunched = makeStore(offline, defaults: defaults, now: wed0750.addingTimeInterval(300))
        XCTAssertNotNil(relaunched.snapshot(at: wed0750.addingTimeInterval(300)), "cached data before any network")
        XCTAssertTrue(relaunched.isStale(at: wed0750.addingTimeInterval(300)))
    }

    @MainActor
    func testCacheForAnotherStationIsIgnored() async throws {
        let defaults = freshDefaults()
        let first = makeStore(try RoutingTransport.standard(), defaults: defaults)
        await first.refresh()
        SettingsStore(defaults: defaults).save(RiderSettings(stationId: "nobel-drive"))
        XCTAssertNil(makeStore(RoutingTransport([:]), defaults: defaults).arrivals)
    }

    @MainActor
    func testUnknownSavedStationFallsBackToDefault() async throws {
        let defaults = freshDefaults()
        SettingsStore(defaults: defaults).save(RiderSettings(stationId: "closed-station"))
        let store = makeStore(try RoutingTransport.standard(), defaults: defaults)
        await store.loadStations()
        XCTAssertEqual(store.settings.stationId, "central-campus")
    }

    @MainActor
    func testLocationWalkOnlyWhenOptedIn() async throws {
        let store = makeStore(try RoutingTransport.standard())
        await store.loadStations()
        let platform = try XCTUnwrap(store.stops.first { $0.id == "77782" }?.coordinate)
        let away = Coordinate(latitude: platform.latitude + 800 / 111_195, longitude: platform.longitude) // ~800 m north

        store.updateLocation(away)
        XCTAssertNil(store.locationWalkMinutes)
        XCTAssertEqual(store.walkMinutes, 5)

        store.updateSettings { $0.useLocation = true }
        let est = try XCTUnwrap(store.locationWalkMinutes)
        XCTAssertGreaterThanOrEqual(est, 10)
        XCTAssertLessThanOrEqual(est, 14)
        XCTAssertEqual(store.walkMinutes, est)
        XCTAssertTrue(store.isUsingLocationWalk)

        store.updateSettings { $0.useLocation = false }
        XCTAssertNil(store.locationWalkMinutes)
        XCTAssertEqual(store.walkMinutes, 5)
    }

    @MainActor
    func testSettingsArePersistedAndClamped() async throws {
        let defaults = freshDefaults()
        let store = makeStore(try RoutingTransport.standard(), defaults: defaults)
        store.updateSettings { $0.walkMinutes = 99; $0.displayMode = .clock; $0.southLabel = "Groceries" }
        let saved = SettingsStore(defaults: defaults).load()
        XCTAssertEqual(saved.walkMinutes, 30)
        XCTAssertEqual(saved.displayMode, .clock)
        XCTAssertEqual(saved.southLabel, "Groceries")
    }

    @MainActor
    func testSwitchingStationDuringARefreshStillLoadsTheNewStation() async throws {
        let store = makeStore(try RoutingTransport.standard())
        async let first: Void = store.refresh()      // Central Campus, in flight
        await store.selectStation("utc")            // must not be skipped
        await first
        XCTAssertEqual(store.arrivals?.stationId, "utc")
        XCTAssertFalse(store.isRefreshing)
    }

    func testErrorMessages() {
        XCTAssertEqual(RushStore.describe(RushAPIError.http(status: 503, code: nil)),
                       "RushSD is having trouble. Showing the last times we have.")
        XCTAssertEqual(RushStore.describe(RushAPIError.http(status: 400, code: "unknown_station")), "Couldn't load this station.")
        XCTAssertEqual(RushStore.describe(URLError(.timedOut)), "You're offline. Showing the last times we have.")
    }
}

import XCTest
@testable import RushSDKit

final class SettingsTests: XCTestCase {
    func testMigrationKeepsOldSettingsButNeverOverwritesSharedOnes() {
        let old = freshDefaults(), shared = freshDefaults()
        SettingsStore(defaults: old).save(RiderSettings(stationId: "utc", displayMode: .clock))
        SharedSettings.migrate(from: old, to: shared)
        XCTAssertEqual(SettingsStore(defaults: shared).load(), RiderSettings(stationId: "utc", displayMode: .clock))

        SettingsStore(defaults: shared).save(RiderSettings(stationId: "nobel-drive"))
        SharedSettings.migrate(from: old, to: shared)
        XCTAssertEqual(SettingsStore(defaults: shared).load().stationId, "nobel-drive")
    }

    func testDefaultsMatchSpec() {
        let s = RiderSettings()
        XCTAssertEqual(s.stationId, "central-campus")
        XCTAssertEqual(s.label(.north), "UTC")
        XCTAssertEqual(s.label(.south), "Nobel")
        XCTAssertEqual(RiderSettings(northLabel: "  ", southLabel: "").label(.north), "UTC")
        XCTAssertEqual(RiderSettings(northLabel: "  ", southLabel: "").label(.south), "Nobel")
        XCTAssertEqual(s.walkMinutes, 5)
        XCTAssertEqual(s.displayMode, .countdown)
        XCTAssertFalse(s.useLocation)
    }

    func testDecodingIsForgiving() throws {
        let empty = try JSONDecoder().decode(RiderSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, RiderSettings())
        let partial = try JSONDecoder().decode(RiderSettings.self,
            from: Data(#"{"walkMinutes": 99, "displayMode": "hologram", "southLabel": "Groceries"}"#.utf8))
        XCTAssertEqual(partial.walkMinutes, 30)
        XCTAssertEqual(partial.displayMode, .countdown)
        XCTAssertEqual(partial.southLabel, "Groceries")
    }

    func testRoundTripThroughStore() throws {
        let suite = "rushsd.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults)
        XCTAssertEqual(store.load(), RiderSettings())
        let s = RiderSettings(stationId: "nobel-drive", walkMinutes: 9, displayMode: .clock, useLocation: true)
        store.save(s)
        XCTAssertEqual(store.load(), s)
    }

    func testEffectiveWalkUsesLocationOnlyWhenOptedIn() {
        var s = RiderSettings(walkMinutes: 5)
        XCTAssertEqual(s.effectiveWalkMinutes(locationEstimate: 12), 5)
        s.useLocation = true
        XCTAssertEqual(s.effectiveWalkMinutes(locationEstimate: 12), 12)
        XCTAssertEqual(s.effectiveWalkMinutes(locationEstimate: nil), 5, "no fix yet: fall back")
        XCTAssertEqual(s.effectiveWalkMinutes(locationEstimate: 45), 30)
    }
}

import XCTest
@testable import RushSDKit

/// Real schedule at Central Campus, Wed 07:50 (fixture):
///   north (UTC):   07:51, 08:06, 08:21, 08:36
///   south (Nobel): 07:54, 08:09, 08:24, 08:39
final class BoardTests: XCTestCase {
    var data: StationArrivals!
    let settings = RiderSettings()

    override func setUpWithError() throws {
        data = try Fixture.decode(StationArrivals.self, "station-arrivals-schedule.json")
    }

    func testSnapshotSkipsUncatchableAndFlagsGoNow() throws {
        let s = Board.snapshot(data, settings: settings, walkMinutes: 5, now: wed0750)
        XCTAssertEqual(s.stationName, "UCSD Central Campus")
        XCTAssertFalse(s.isLive)

        let north = try XCTUnwrap(s.north)
        XCTAssertEqual(north.label, "UTC")
        XCTAssertEqual(north.next?.arrivalTime, at(16 * 60), "07:51 is 1 min away: too late, skip to 08:06")
        XCTAssertEqual(north.state, .plain)
        XCTAssertEqual(north.following.map(\.arrivalTime), [at(31 * 60), at(46 * 60)])

        let south = try XCTUnwrap(s.south)
        XCTAssertEqual(south.label, "Nobel")
        XCTAssertEqual(south.next?.arrivalTime, at(4 * 60), "07:54 is 4 min away: go now")
        XCTAssertEqual(south.state, .goNow)
        XCTAssertTrue(s.anyGoNow)
    }

    func testRowsChangeAtTransitions() throws {
        // 07:51: southbound 07:54 is now 3 min away, still catchable.
        XCTAssertEqual(Board.snapshot(data, settings: settings, walkMinutes: 5, now: at(60)).south?.state, .goNow)
        // 07:51:01: under 3 min, moves on to 08:09.
        let later = Board.snapshot(data, settings: settings, walkMinutes: 5, now: at(61))
        XCTAssertEqual(later.south?.next?.arrivalTime, at(19 * 60))
        XCTAssertEqual(later.south?.state, .plain)
        // 07:59: northbound 08:06 is 7 min away, go now.
        XCTAssertEqual(Board.snapshot(data, settings: settings, walkMinutes: 5, now: at(9 * 60)).north?.state, .goNow)
    }

    func testLongerWalkChangesTheAnswer() {
        // With a 12 min walk, 07:54 (4 min) is too late; 08:09 (19 min) is not yet go-now (14 min lead).
        let s = Board.snapshot(data, settings: settings, walkMinutes: 12, now: wed0750)
        XCTAssertEqual(s.south?.next?.arrivalTime, at(19 * 60))
        XCTAssertEqual(s.south?.state, .plain)
    }

    func testTerminalHasNoNorthRow() throws {
        let utc = try Fixture.decode(StationArrivals.self, "station-arrivals-utc.json")
        let s = Board.snapshot(utc, settings: settings, walkMinutes: 5, now: utc.generatedAt)
        XCTAssertNil(s.north)
        XCTAssertNotNil(s.south)
    }

    func testEmptyPlatformHasNoNext() {
        let empty = StationArrivals(stationId: "x", stationName: "X", generatedAt: wed0750, source: .schedule,
                                    north: PlatformArrivals(stopId: "1", label: "To UTC", arrivals: []), south: nil)
        let s = Board.snapshot(empty, settings: settings, walkMinutes: 5, now: wed0750)
        XCTAssertNil(s.north?.next)
        XCTAssertEqual(s.north?.state, .plain)
        XCTAssertFalse(s.anyGoNow)
    }

    func testCustomLabels() {
        var custom = settings
        custom.southLabel = "Groceries"
        XCTAssertEqual(Board.snapshot(data, settings: custom, walkMinutes: 5, now: wed0750).south?.label, "Groceries")
    }

    func testTimelineStartsNowAndMatchesSnapshotsAtEveryEntry() {
        let entries = Board.timeline(data, settings: settings, walkMinutes: 5, now: wed0750, horizon: 3600)
        XCTAssertEqual(entries.first?.date, wed0750)
        let dates = entries.map(\.date)
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertEqual(Set(dates).count, dates.count)
        XCTAssertTrue(dates.allSatisfy { $0 >= wed0750 && $0 <= at(3600) })
        // 07:51:01 (south 07:54 drops just under 3 min away) and 07:59 (north 08:06 turns go-now) are both entries.
        XCTAssertTrue(dates.contains(at(61)))
        XCTAssertEqual(entries.first { $0.date == at(61) }?.south?.next?.arrivalTime, at(19 * 60),
                       "the row must move on in this entry, not at the next transition")
        XCTAssertTrue(dates.contains(at(9 * 60)))
        for e in entries {
            XCTAssertEqual(e, Board.snapshot(data, settings: settings, walkMinutes: 5, now: e.date))
        }
    }

    func testTimelineRespectsMaxEntries() {
        XCTAssertEqual(Board.timeline(data, settings: settings, walkMinutes: 5, now: wed0750,
                                      horizon: 4 * 3600, maxEntries: 3).count, 3)
    }
}

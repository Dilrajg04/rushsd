import XCTest
@testable import RushSDKit

final class WalkEstimateTests: XCTestCase {
    let platform = Coordinate(latitude: 32.8795, longitude: -117.2343)

    /// A point `meters` due north of `c`.
    func north(of c: Coordinate, meters: Double) -> Coordinate {
        Coordinate(latitude: c.latitude + meters / 111_195, longitude: c.longitude)
    }

    func testDistance() {
        XCTAssertEqual(WalkEstimate.distanceMeters(platform, north(of: platform, meters: 400)), 400, accuracy: 1)
        XCTAssertEqual(WalkEstimate.distanceMeters(platform, platform), 0, accuracy: 0.001)
    }

    func testMinutesRoundUpWithDetour() {
        // 400 m * 1.3 / 80 m/min = 6.5 -> 7 min
        XCTAssertEqual(WalkEstimate.minutes(from: north(of: platform, meters: 400), to: platform), 7)
    }

    func testMinutesClamp() {
        XCTAssertEqual(WalkEstimate.minutes(from: platform, to: platform), 1)
        XCTAssertEqual(WalkEstimate.minutes(from: north(of: platform, meters: 20_000), to: platform), 30)
    }
}

final class FormatTests: XCTestCase {
    func testCountdownRoundsDown() {
        XCTAssertEqual(RushFormat.minutesUntil(at(119), from: wed0750), 1)
        XCTAssertEqual(RushFormat.countdownText(at(59), from: wed0750), "Now")
        XCTAssertEqual(RushFormat.countdownText(at(4 * 60 + 30), from: wed0750), "4 min")
        XCTAssertEqual(RushFormat.countdownText(at(-60), from: wed0750), "Now")
    }

    func testClockUsesSanDiegoTime() {
        // ICU may put a narrow no-break space before AM/PM.
        let us = RushFormat.clockText(at(4 * 60), locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "\u{202F}", with: " ")
        XCTAssertEqual(us, "7:54 AM")
        XCTAssertEqual(RushFormat.clockText(at(4 * 60), locale: Locale(identifier: "en_GB")), "07:54")
    }

    func testTextFollowsDisplayMode() {
        XCTAssertEqual(RushFormat.text(at(4 * 60), mode: .countdown, now: wed0750), "4 min")
        XCTAssertEqual(RushFormat.text(at(4 * 60), mode: .clock, now: wed0750, locale: Locale(identifier: "en_GB")), "07:54")
    }
}

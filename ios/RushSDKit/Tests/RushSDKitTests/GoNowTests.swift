import XCTest
@testable import RushSDKit

final class GoNowTests: XCTestCase {
    // Spec, walk w = 5: plain t > 7 min, go now 3...7 min, too late t < 3 min.
    func testFiveMinuteWalk() {
        let rule = GoNowRule(walkMinutes: 5)
        XCTAssertEqual(rule.cutoffMinutes, 3)
        XCTAssertEqual(rule.state(arrival: at(8 * 60), now: wed0750), .plain)
        XCTAssertEqual(rule.state(arrival: at(7 * 60 + 1), now: wed0750), .plain)
        XCTAssertEqual(rule.state(arrival: at(7 * 60), now: wed0750), .goNow)
        XCTAssertEqual(rule.state(arrival: at(3 * 60), now: wed0750), .goNow)
        XCTAssertEqual(rule.state(arrival: at(3 * 60 - 1), now: wed0750), .tooLate)
        XCTAssertEqual(rule.state(arrival: at(-30), now: wed0750), .tooLate)
    }

    func testEightMinuteWalk() {
        let rule = GoNowRule(walkMinutes: 8)
        XCTAssertEqual(rule.cutoffMinutes, 4)
        XCTAssertEqual(rule.state(arrival: at(10 * 60), now: wed0750), .goNow)
        XCTAssertEqual(rule.state(arrival: at(10 * 60 + 1), now: wed0750), .plain)
        XCTAssertEqual(rule.state(arrival: at(4 * 60 - 1), now: wed0750), .tooLate)
    }

    func testWalkIsClampedAndBufferConfigurable() {
        XCTAssertEqual(GoNowRule(walkMinutes: 0).walkMinutes, 1)
        XCTAssertEqual(GoNowRule(walkMinutes: 0).cutoffMinutes, 1)
        XCTAssertEqual(GoNowRule(walkMinutes: 99).walkMinutes, 30)
        XCTAssertEqual(GoNowRule(walkMinutes: 5, bufferMinutes: 0).goNowLead, 300)
        XCTAssertEqual(GoNowRule(walkMinutes: 5, bufferMinutes: -3).bufferMinutes, 0)
    }
}

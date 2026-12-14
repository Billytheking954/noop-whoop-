import XCTest
@testable import NOOPiOS

@MainActor
final class GaugePollTests: XCTestCase {
    func testAutomaticReadsOverConnectedDay() {
        let start = Date(timeIntervalSince1970: 1000)
        var poll = BLEManager.GaugePoll()
        var last: Date?
        var baseline = 0
        var oldLast: Date?
        for tick in 0..<2880 {
            let now = start.addingTimeInterval(Double(tick * 30))
            if BLEManager.shouldPollWhoop5Battery(lastReadAt: oldLast, now: now) {
                baseline += 1
                oldLast = now
            }
            if poll.due(last: last, now: now, charging: false, threshold: 0) {
                last = now
                poll.requested()
                poll.received(69)
            }
        }
        XCTAssertEqual(baseline, 1440)
        XCTAssertEqual(poll.reads, 288)
    }

    func testRetryAndPowerBoundaries() {
        var poll = BLEManager.GaugePoll()
        let last = Date()
        @MainActor func due(_ seconds: Double, charging: Bool = false, threshold: Int = 0) -> Bool {
            poll.due(last: last, now: last.addingTimeInterval(seconds),
                     charging: charging, threshold: threshold)
        }
        poll.received(69)
        XCTAssertTrue(poll.due(last: nil, now: last, charging: false, threshold: 0))
        XCTAssertFalse(due(299))
        XCTAssertTrue(due(300))
        XCTAssertTrue(due(-1))
        XCTAssertTrue(due(30, charging: true))
        XCTAssertTrue(due(60, threshold: 67))
        poll.requested()
        XCTAssertFalse(due(59))
        XCTAssertTrue(due(60))
        poll.received(20)
        XCTAssertTrue(due(60))
        poll.received(255)
        XCTAssertTrue(due(60))
    }
}

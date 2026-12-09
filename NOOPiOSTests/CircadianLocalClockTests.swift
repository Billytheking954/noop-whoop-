import XCTest
@testable import NOOPiOS

final class CircadianLocalClockTests: XCTestCase {
    private func clock(_ iso: String, _ zone: String) throws -> (hour: Double, day: Int) {
        let instant = try XCTUnwrap(ISO8601DateFormatter().date(from: iso))
        return CircadianLocalClock.components(at: Int(instant.timeIntervalSince1970),
                                             in: try XCTUnwrap(TimeZone(identifier: zone)))
    }
    func testSydneyAutumnFoldUsesEachRecordedInstantOffset() throws {
        let first = try clock("2027-04-03T15:30:00Z", "Australia/Sydney")
        let second = try clock("2027-04-03T16:30:00Z", "Australia/Sydney")
        XCTAssertEqual(first.hour, 2.5)
        XCTAssertEqual(second.hour, 2.5)
        XCTAssertEqual(first.day, 20270404)
        XCTAssertEqual(second.day, first.day)
    }
    func testSydneySpringGapDoesNotInventTheSkippedHour() throws {
        XCTAssertEqual(try clock("2027-10-02T15:30:00Z", "Australia/Sydney").hour, 1.5)
        XCTAssertEqual(try clock("2027-10-02T16:30:00Z", "Australia/Sydney").hour, 3.5)
    }
    func testAustralianHalfHourOffsetsKeepLocalDateRollover() throws {
        let darwin = try clock("2027-01-01T14:30:00Z", "Australia/Darwin")
        let adelaide = try clock("2027-01-01T14:30:00Z", "Australia/Adelaide")
        XCTAssertEqual(darwin.hour, 0)
        XCTAssertEqual(adelaide.hour, 1)
        XCTAssertEqual(darwin.day, 20270102)
        XCTAssertEqual(adelaide.day, darwin.day)
    }
}

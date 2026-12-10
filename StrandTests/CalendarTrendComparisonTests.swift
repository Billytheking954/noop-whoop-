import XCTest
import StrandDesign
#if os(iOS)
@testable import NOOPiOS
#else
@testable import Strand
#endif

final class CalendarTrendComparisonTests: XCTestCase {
    private func point(_ day: Int, _ value: Double) -> TrendPoint {
        TrendPoint(date: Date(timeIntervalSince1970: Double(day - 1) * 86400), value: value)
    }

    func testSparseCalendarComparison() {
        let points = [point(1, 40), point(2, 40), point(3, 40), point(4, 80), point(13, 80), point(14, 80)]
        func compare(_ points: [TrendPoint]) -> HostedTrendData.CalendarComparison? {
            HostedTrendData.calendarComparison(points: points, todayKey: "1970-01-14", days: 14)
        }
        let result = compare(points)
        XCTAssertEqual(result?.delta, 30)
        XCTAssertEqual(result?.earlierCount, 4)
        XCTAssertEqual(result?.recentCount, 2)
        XCTAssertEqual(compare(points + [point(1, 40)]), result)
        XCTAssertNil(compare(points + [point(1, 90)]))
        XCTAssertEqual(compare(points + [point(15, 1000), point(12, .nan)]), result)
        XCTAssertNil(compare([point(1, 40), point(13, 80), point(14, 80)]))
    }

    func testOddWindowDropsMiddleDay() {
        let result = HostedTrendData.calendarComparison(
            points: [point(1, 40), point(2, 40), point(4, 999), point(6, 80), point(7, 80)],
            todayKey: "1970-01-07", days: 7)
        XCTAssertEqual(result?.delta, 40)
        XCTAssertEqual(result?.earlierCount, 2)
        XCTAssertEqual(result?.recentCount, 2)
    }
}

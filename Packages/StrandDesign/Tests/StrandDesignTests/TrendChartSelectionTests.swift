#if !os(watchOS)
import XCTest
@testable import StrandDesign

final class TrendChartSelectionTests: XCTestCase {
    func testUnboundedCursorRespectsSegmentGapsAndEmptyDomainEdges() {
        func t(_ seconds: Int) -> Date { Date(timeIntervalSince1970: Double(seconds)) }
        let points = [
            TrendPoint(date: t(0), value: 54, segment: "a"),
            TrendPoint(date: t(60), value: 56, segment: "a"),
            TrendPoint(date: t(300), value: 65, segment: "b")
        ]
        for time in [-1, 61, 180, 299, 301] {
            let readout = TrendChartSelection.cursor(t(time)).resolve(in: points, tolerance: nil)
            XCTAssertNil(readout.point)
            XCTAssertEqual(readout.date, t(time))
        }
        XCTAssertEqual(TrendChartSelection.cursor(t(30)).resolve(in: points, tolerance: nil).point?.value, 54)
        XCTAssertEqual(TrendChartSelection.cursor(t(300)).resolve(in: points, tolerance: nil).point?.value, 65)
        XCTAssertEqual(TrendChartSelection.reading(t(60)).markerDate, t(60))
        XCTAssertEqual(TrendChartSelection.cursor(t(60)).markerDate, t(60))
        XCTAssertNil(TrendChartSelection.latest.markerDate)
    }

    func testSelectionDoesNotFallbackInGap() {
        func t(_ seconds: Int) -> Date { Date(timeIntervalSince1970: Double(seconds)) }
        let points = [TrendPoint(date: t(0), value: 54), TrendPoint(date: t(60), value: 56),
                      TrendPoint(date: t(300), value: 65)]
        XCTAssertEqual(TrendChartSelection.latest.resolve(in: points, tolerance: 30).point?.value, 65)
        let gap = TrendChartSelection.cursor(t(180)).resolve(in: points, tolerance: 30)
        XCTAssertNil(gap.point)
        XCTAssertEqual(gap.date, t(180))
        XCTAssertEqual(TrendChartSelection.cursor(t(60)).resolve(in: points, tolerance: 30).point?.value, 56)
        XCTAssertEqual(TrendChartSelection.cursor(t(30)).resolve(in: points, tolerance: 30).point?.value, 54)
        XCTAssertNil(TrendChartSelection.reading(t(60)).resolve(in: [points[0], points[2]], tolerance: 300).point)
        XCTAssertEqual(TrendChartSelection.reading(t(60)).resolve(in: [TrendPoint(date: t(60), value: 58)], tolerance: 30).point?.value, 58)
        XCTAssertNil(TrendChartSelection.latest.resolve(in: [], tolerance: 30).point)
    }
}
#endif

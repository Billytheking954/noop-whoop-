import XCTest
import WhoopStore
@testable import NOOPiOS

@MainActor
final class TodayBloodOxygenTests: XCTestCase {
    private let estimates = ["2026-12-10": 95.0, "2026-12-11": 98.0]

    private func row(_ day: String, oxygen: Double? = nil) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: nil, efficiency: nil, deepMin: nil,
                    remMin: nil, lightMin: nil, disturbances: nil, restingHr: 55,
                    avgHrv: nil, recovery: nil, strain: nil, exerciseCount: nil,
                    spo2Pct: oxygen)
    }

    func testEstimateBelongsToSelectedNightAndRequiresOptIn() {
        let selected = "2026-12-10"
        let past = TodayBloodOxygen(day: selected, isToday: false, current: row(selected),
                                    prior: row("2026-12-09", oxygen: 96),
                                    estimates: estimates, estimatesEnabled: true)
        XCTAssertEqual(past.value, 95)
        XCTAssertTrue(past.isEstimate)
        XCTAssertEqual(past.caption, String(localized: "strap estimate (unverified)"))

        for day in ["2026-12-09", "2026-12-12"] {
            let missing = TodayBloodOxygen(day: day, isToday: day == "2026-12-12", current: nil,
                                           prior: nil, estimates: estimates, estimatesEnabled: true)
            XCTAssertNil(missing.value)
            XCTAssertFalse(missing.isEstimate)
            XCTAssertEqual(missing.formatted, "—")
        }
        let disabled = TodayBloodOxygen(day: selected, isToday: true, current: nil, prior: nil,
                                        estimates: estimates, estimatesEnabled: false)
        XCTAssertNil(disabled.value)
        XCTAssertNil(disabled.caption)
    }

    func testCalibratedReadingWinsAndPriorValueNamesItsActualNight() {
        let day = "2026-12-11"
        let days = [row("2026-12-07", oxygen: 97), row("2026-12-10"), row("2026-12-13", oxygen: 99)]
        let prior = Repository.lastSpo2Day(days: days, todayKey: day)
        let carried = TodayBloodOxygen(day: day, isToday: true, current: row(day), prior: prior,
                                       estimates: estimates, estimatesEnabled: true)
        XCTAssertEqual(carried.value, 97)
        XCTAssertFalse(carried.isEstimate)
        XCTAssertEqual(carried.caption, TodayView.carriedCaption(priorDayKey: "2026-12-07", todayKey: day))

        let measured = TodayBloodOxygen(day: day, isToday: true, current: row(day, oxygen: 96),
                                        prior: prior, estimates: estimates, estimatesEnabled: true)
        XCTAssertEqual(measured.value, 96)
        XCTAssertFalse(measured.isEstimate)
        XCTAssertNil(measured.caption)
    }

    func testEstimateTrendStopsAtSelectionAndUsesFourteenCalendarDays() {
        let points = ["2026-11-26": 92.0, "2026-11-27": 93, "2026-12-10": 95, "2026-12-11": 98]
        XCTAssertEqual(TodayView.oxygenEstimateTrend(ending: "2026-12-10", estimates: points), [93, 95])
    }
}

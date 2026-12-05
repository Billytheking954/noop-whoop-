import XCTest
import WhoopStore
#if os(iOS)
@testable import NOOPiOS
#else
@testable import Strand
#endif

/// Nap debt-credit wiring: the Sleep tab must credit only actual asleep minutes from blocks outside
/// the canonical main-night group. The scalar debt arithmetic is pinned in StrandAnalytics tests;
/// these app-target tests pin the session classification/decoding seam. Android mirrors both cases.
final class SleepNapDebtTests: XCTestCase {

    private let midnight = 1_749_513_600

    private func session(start: Int, durationMin: Int, stages: String) -> CachedSleepSession {
        CachedSleepSession(startTs: start, endTs: start + durationMin * 60,
                           efficiency: nil, restingHr: nil, avgHrv: nil, stagesJSON: stages)
    }

    func testAfternoonNapContributesItsAsleepMinutes() {
        let nightStart = midnight - 60 * 60
        let napStart = midnight + 14 * 60 * 60
        let night = session(
            start: nightStart, durationMin: 416,
            stages: #"{"awake":24,"light":214,"deep":82,"rem":96}"#) // 392 asleep
        let nap = session(
            start: napStart, durationMin: 50,
            stages: #"{"awake":2,"light":30,"deep":10,"rem":8}"#) // 48 asleep

        XCTAssertEqual(SleepView.napSleepMinutes([night, nap]), 48, accuracy: 1e-9)
    }

    func testBridgedMainNightFragmentsAreNotDoubleCreditedAsNaps() {
        let firstStart = midnight - 60 * 60                 // 23:00
        let secondStart = midnight + 90 * 60                // 01:30, 30-minute gap
        let napStart = midnight + 14 * 60 * 60
        let first = session(
            start: firstStart, durationMin: 120,
            stages: #"{"awake":10,"light":70,"deep":25,"rem":15}"#)
        let second = session(
            start: secondStart, durationMin: 210,
            stages: #"{"awake":15,"light":120,"deep":40,"rem":35}"#)
        let nap = session(
            start: napStart, durationMin: 50,
            stages: #"{"awake":2,"light":30,"deep":10,"rem":8}"#)

        XCTAssertEqual(SleepView.napSleepMinutes([first, second, nap]), 48, accuracy: 1e-9)
    }
    func testEditedNapCreditClipsBothBoundsAndDeduplicatesStages() {
        let main = session(start: midnight, durationMin: 480, stages: #"{"light":420,"awake":60}"#)
        let start = midnight + 14 * 3600
        let json = """
        [{"start":\(start - 300),"end":\(start + 5400),"stage":"light"},
         {"start":\(start - 300),"end":\(start + 5400),"stage":"light"}]
        """
        let nap = session(start: start, durationMin: 30, stages: json)
        XCTAssertEqual(SleepView.napSleepMinutes([main, nap]), 30, accuracy: 0.000001)
    }

    func testImpossibleNapTotalsCannotEarnDebtCredit() {
        let main = session(start: midnight, durationMin: 480, stages: #"{"light":420,"awake":60}"#)
        let nap = session(start: midnight + 14 * 3600, durationMin: 10, stages: #"{"light":40}"#)
        XCTAssertEqual(SleepView.napSleepMinutes([main, nap]), 0)
    }

}

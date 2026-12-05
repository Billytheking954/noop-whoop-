import XCTest
@testable import StrandAnalytics

final class SleepRecordAccountingTests: XCTestCase {
    func testDailyAndPresentationAccountingAgreeWithDuplicateConflictAndEditedBounds() throws {
        let blocks: [SleepRecordAccounting.Block] = [.init(start: 100, end: 700, stagesJSON:
            #"[{"start":0,"end":900,"stage":"light"},{"start":0,"end":900,"stage":"light"},{"start":400,"end":460,"stage":"wake"}]"#)]
        let analysis = SleepRecordAccounting(start: 100, end: 700, blocks: blocks)
        let daily = try XCTUnwrap(SleepStageTotals.accountedDaily(start: 100, end: 700, blocks: blocks))
        XCTAssertEqual(analysis.minutes?.asleep, 9)
        XCTAssertEqual(daily.totalSleepMin, analysis.minutes?.asleep)
        XCTAssertEqual(analysis.unknownSeconds, 60)
        XCTAssertNil(daily.efficiency)
        XCTAssertEqual(daily.efficiency, analysis.efficiency)
    }

    func testMixedUntimedTotalsContributeWithoutInventingWakePositions() throws {
        let analysis = SleepRecordAccounting(start: 100, end: 700, blocks: [
            .init(start: 100, end: 400, stagesJSON: #"[{"start":100,"end":400,"stage":"light"}]"#),
            .init(start: 460, end: 700, stagesJSON: #"{"awake":4}"#)
        ])
        XCTAssertEqual(analysis.minutes?.awake, 4)
        XCTAssertEqual(analysis.minutes?.asleep, 5)
        XCTAssertEqual(analysis.unknownSeconds, 60)
        XCTAssertTrue(try XCTUnwrap(analysis.evidence).wakeBouts.isEmpty)
        XCTAssertTrue(analysis.hasUntimedStages)
    }

    func testOverlappingUntimedTotalsCannotBeAllocatedTwice() {
        let analysis = SleepRecordAccounting(start: 100, end: 700, blocks: [
            .init(start: 100, end: 700, stagesJSON: #"{"light":10}"#),
            .init(start: 100, end: 700, stagesJSON: #"{"light":10}"#)
        ])
        XCTAssertNil(analysis.minutes)
        XCTAssertNil(analysis.efficiency)
    }

    func testMissingAndNegativeTotalsAreNotZeroAwakeClaims() {
        for json in ["{}", #"{"light":10,"awake":-1}"#, #"{"light":11}"#] {
            let analysis = SleepRecordAccounting(start: 100, end: 700,
                blocks: [.init(start: 100, end: 700, stagesJSON: json)])
            XCTAssertNil(analysis.minutes)
            XCTAssertNil(analysis.efficiency)
        }
    }

    func testEditedDailyUsesExplicitEndRatherThanSummedStages() throws {
        let json = #"[{"start":100,"end":1000,"stage":"light"}]"#
        let daily = try XCTUnwrap(SleepStageTotals.dailyAggregateHonoringEditsWithBounds(
            detected: [(startTs: 100, stagesJSON: json)], edited: [100: json],
            onsetByStart: [100: 400], endByStart: [100: 700]))
        XCTAssertEqual(daily.sleep.totalSleepMin, 5)
        XCTAssertEqual(daily.sleep.efficiency, 1)
    }

    func testTimedAggregateAndHypnogramUseIdenticalDeduplication() throws {
        let json = #"[{"start":100,"end":400,"stage":"light"},{"start":400,"end":700,"stage":"awake"}]"#
        let aggregate = try XCTUnwrap(SleepStageTotals.dailyAggregate([json, json]))
        XCTAssertEqual(aggregate.totalSleepMin, 5)
        XCTAssertEqual(aggregate.efficiency, 0.5)
        XCTAssertEqual(SleepStageTotals.minutes(fromStagesJSON: json)?.awake, 5)
    }
}

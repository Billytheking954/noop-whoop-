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
    func testTimedSecondsDoNotLosePrecisionThroughMinuteConversion() {
        let analysis = SleepRecordAccounting(start: 100, end: 700, blocks: [
            .init(start: 100, end: 700, stagesJSON:
                #"[{"start":100,"end":400,"stage":"light"},{"start":400,"end":430,"stage":"wake"},{"start":500,"end":700,"stage":"deep"}]"#)
        ])
        XCTAssertEqual(analysis.asleepSeconds, 500)
        XCTAssertEqual(analysis.seconds("wake"), 30)
        XCTAssertEqual(analysis.classifiedSeconds, 530)
        XCTAssertEqual(analysis.unknownSeconds, 70)
    }

    func testCoverageIncludesMixedTotalsWithoutInventingTiming() throws {
        let analysis = SleepRecordAccounting(start: 100, end: 700, blocks: [
            .init(start: 100, end: 400, stagesJSON: #"[{"start":100,"end":400,"stage":"light"}]"#),
            .init(start: 400, end: 700, stagesJSON: #"{"awake":5}"#)
        ])
        XCTAssertEqual(analysis.stageCoverage, 1)
        XCTAssertEqual(analysis.classifiedSeconds, 600)
        XCTAssertEqual(analysis.unknownSeconds, 0)
        XCTAssertEqual(analysis.efficiency, 0.5)
        XCTAssertEqual(try XCTUnwrap(analysis.evidence).classifiedSeconds, 300)
        XCTAssertTrue(try XCTUnwrap(analysis.evidence).wakeBouts.isEmpty)
    }

    func testMissingOrRejectedRecordsLeaveWholeWindowUnclassified() {
        for json in [nil, "{}", #"{"light":11}"#, #"{"light":-1,"awake":11}"#] as [String?] {
            let analysis = SleepRecordAccounting(start: 100, end: 700,
                blocks: [.init(start: 100, end: 700, stagesJSON: json)])
            XCTAssertNil(analysis.minutes)
            XCTAssertEqual(analysis.unknownSeconds, 600)
            XCTAssertEqual(analysis.stageCoverage, 0)
            XCTAssertNil(analysis.efficiency)
        }
    }

    func testSubsecondUnknownIsNotRoundedIntoCompleteEfficiency() {
        let analysis = SleepRecordAccounting(start: 0, end: 60,
            blocks: [.init(start: 0, end: 60, stagesJSON: #"{"light":0.995}"#)])
        XCTAssertNil(analysis.efficiency)
        XCTAssertLessThan(analysis.stageCoverage ?? 1, 1)
        let excessive = SleepRecordAccounting(start: 0, end: 60,
            blocks: [.init(start: 0, end: 60, stagesJSON: #"{"light":1.005}"#)])
        XCTAssertNil(excessive.minutes)
    }

    func testSharedOnsetKeepsGenuineFirstSleepAndSkipsOnlySpuriousLead() {
        let main = SleepRecordAccounting.Block(start: 2100, end: 23700, stagesJSON: #"{"light":360}"#)
        let stub = SleepRecordAccounting.Block(start: 0, end: 1800, stagesJSON: #"{"light":1,"awake":29}"#)
        let genuine = SleepRecordAccounting.Block(start: 0, end: 1800, stagesJSON: #"{"light":30}"#)
        XCTAssertEqual(SleepRecordAccounting.nightStart([main, stub]), main.start)
        XCTAssertEqual(SleepRecordAccounting.nightStart([main, genuine]), genuine.start)
        XCTAssertEqual(SleepRecordAccounting.nightStart([stub]), stub.start)
        XCTAssertNil(SleepRecordAccounting.nightStart([]))
    }

}

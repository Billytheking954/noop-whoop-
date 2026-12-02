import XCTest
@testable import StrandAnalytics

final class SleepEvidenceSummaryTests: XCTestCase {
    func testFortyThreeMinutesAwakeDoesNotExplainSeventySevenMissingMinutes() {
        let summary = SleepEvidenceSummary(start: 0, end: 8 * 3600, stages: [
            .init(start: 0, end: 6 * 3600, stage: "light"),
            .init(start: 6 * 3600, end: 6 * 3600 + 43 * 60, stage: "awake")
        ])
        XCTAssertEqual(summary.awakeSeconds, 43 * 60)
        XCTAssertEqual(summary.asleepSeconds, 6 * 3600)
        XCTAssertEqual(summary.unknownSeconds, 77 * 60)
        XCTAssertNil(summary.efficiency)
        XCTAssertEqual(summary.classifiedSeconds + summary.unknownSeconds, summary.windowSeconds)
    }

    func testDuplicatesClipAndConflictsRemainUnknown() {
        let segments: [StageSegment] = [
            .init(start: -100, end: 300, stage: "light"),
            .init(start: -100, end: 300, stage: "light"),
            .init(start: 200, end: 400, stage: " WAKE "),
            .init(start: 400, end: 800, stage: "deep")
        ]
        let summary = SleepEvidenceSummary(start: 0, end: 600, stages: segments)
        XCTAssertEqual(summary.asleepSeconds, 400)
        XCTAssertEqual(summary.awakeSeconds, 100)
        XCTAssertEqual(summary.unknownSeconds, 100)
        XCTAssertEqual(summary.intervals, SleepEvidenceSummary(start: 0, end: 600, stages: segments.reversed()).intervals)
    }

    func testBriefWakeIsPreservedAndAdjacentWakeAliasesCoalesce() {
        let summary = SleepEvidenceSummary(start: 0, end: 600, stages: [
            .init(start: 0, end: 300, stage: "light"),
            .init(start: 300, end: 330, stage: "wake"),
            .init(start: 330, end: 360, stage: "awake"),
            .init(start: 360, end: 600, stage: "light")
        ])
        XCTAssertEqual(summary.wakeBouts, [.init(start: 300, end: 360, stage: "wake")])
        XCTAssertEqual(summary.efficiency, 0.9)
    }

    func testUnknownAndEmptyInputsCannotBecomeSleep() {
        let empty = SleepEvidenceSummary(start: 0, end: 600, stages: [])
        XCTAssertEqual(empty.unknownSeconds, 600)
        XCTAssertNil(empty.efficiency)
        XCTAssertEqual(SleepStager.efficiency(start: 0, end: 600, stages: []), 0)
        let future = SleepEvidenceSummary(start: 0, end: 600,
            stages: [.init(start: 0, end: 600, stage: "unrecognised")])
        XCTAssertEqual(future.unknownSeconds, 600)
        XCTAssertEqual(future.asleepSeconds, 0)
    }

    func testEfficiencyDoesNotCountMissingDataAsSleep() {
        let stages: [StageSegment] = [.init(start: 0, end: 60, stage: "wake"),
                                      .init(start: 60, end: 120, stage: "light")]
        XCTAssertEqual(SleepStager.efficiency(start: 0, end: 600, stages: stages), 0.1)
        XCTAssertNil(SleepEvidenceSummary(start: 0, end: 600, stages: stages).efficiency)
    }

    func testInvalidWindowAndOutOfBoundsRows() {
        XCTAssertTrue(SleepEvidenceSummary(start: 10, end: 0, stages: []).intervals.isEmpty)
        let summary = SleepEvidenceSummary(start: 10, end: 20, stages: [
            .init(start: 0, end: 10, stage: "wake"), .init(start: 20, end: 30, stage: "deep"),
            .init(start: 18, end: 12, stage: "light")])
        XCTAssertEqual(summary.unknownSeconds, 10)
    }
}

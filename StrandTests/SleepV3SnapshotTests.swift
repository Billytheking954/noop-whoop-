import XCTest
import WhoopStore
import StrandDesign
#if os(iOS)
@testable import NOOPiOS
#else
@testable import Strand
#endif

final class SleepV3SnapshotTests: XCTestCase {
    private func night(json: String, stages: Stages = Stages(awake: 0, light: 0, deep: 0, rem: 0)) -> Night {
        Night(session: CachedSleepSession(startTs: 100, endTs: 700, efficiency: nil,
            restingHr: nil, avgHrv: nil, stagesJSON: json), stages: stages)
    }

    func testTimelineTotalsUseClippedSegmentsNotStaleSummary() throws {
        let value = SleepV3Snapshot(night: night(json:
            #"[{"start":0,"end":400,"stage":"light"},{"start":400,"end":430,"stage":"wake"},{"start":500,"end":900,"stage":"deep"}]"#))
        let evidence = try XCTUnwrap(value.evidence)
        XCTAssertEqual(evidence.asleepSeconds, 500)
        XCTAssertEqual(value.asleepSeconds, 500)
        XCTAssertEqual(value.windowSeconds, 600)
        XCTAssertEqual(evidence.asleepSeconds + evidence.awakeSeconds + evidence.unknownSeconds, value.windowSeconds)
        XCTAssertEqual(evidence.awakeSeconds, 30)
        XCTAssertEqual(evidence.unknownSeconds, 70)
        XCTAssertEqual(value.seconds(for: .awake), 30)
        XCTAssertNil(evidence.efficiency)
    }

    func testImportedTotalsCannotManufactureTimelineOrAwakeBouts() {
        let value = SleepV3Snapshot(night: night(json: #"{"light":7,"awake":2}"#,
            stages: Stages(awake: 2, light: 7, deep: 0, rem: 0)))
        XCTAssertNil(value.evidence)
        XCTAssertEqual(value.seconds(for: .awake), 120)
        XCTAssertEqual(value.unknownSeconds, 60)
    }

    func testImpossibleOrMissingTotalsStayUnavailable() {
        let impossible = SleepV3Snapshot(night: night(json: #"{"light":100}"#,
            stages: Stages(awake: 0, light: 100, deep: 0, rem: 0)))
        XCTAssertNil(impossible.stages)
        XCTAssertEqual(impossible.unknownSeconds, 600)
        let missing = SleepV3Snapshot(night: night(json: "[]"))
        XCTAssertNil(missing.stages)
        XCTAssertEqual(missing.unknownSeconds, 600)
    }

    func testMixedFragmentsPreserveTimedEvidenceWithoutPlacingUntimedTotals() throws {
        let timed = CachedSleepSession(startTs: 100, endTs: 400, efficiency: nil,
            restingHr: nil, avgHrv: nil, stagesJSON: #"[{"start":100,"end":400,"stage":"light"}]"#)
        let totalsOnly = CachedSleepSession(startTs: 460, endTs: 700, efficiency: nil,
            restingHr: nil, avgHrv: nil, stagesJSON: #"{"awake":4}"#)
        var combined = night(json: "[]", stages: Stages(awake: 4, light: 5, deep: 0, rem: 0))
        combined.sourceBlocks = [timed, totalsOnly]

        let value = SleepV3Snapshot(night: combined)
        let evidence = try XCTUnwrap(value.evidence)
        XCTAssertEqual(value.blocks.count, 2)
        XCTAssertEqual(value.asleepSeconds, 300)
        XCTAssertEqual(value.unknownSeconds, 60)
        XCTAssertEqual(value.seconds(for: .awake), 240)
        XCTAssertTrue(value.hasUntimedStages)
        XCTAssertEqual(try XCTUnwrap(value.stageCoverage), 0.9, accuracy: 0.000001)
        XCTAssertEqual(evidence.classifiedSeconds, 300)
        XCTAssertTrue(evidence.wakeBouts.isEmpty)
        XCTAssertNil(evidence.efficiency)
    }

    func testImportedTotalsExceedingWindowByOneSecondAreUnavailable() {
        let value = SleepV3Snapshot(night: night(json: #"{"light":10,"awake":0.016666666666666666}"#,
            stages: Stages(awake: 1.0 / 60, light: 10, deep: 0, rem: 0)))
        XCTAssertNil(value.stages)
        XCTAssertEqual(value.unknownSeconds, 600)
    }

    func testOverlappingDuplicateStagesAreNotDoubleCounted() {
        let value = SleepV3Snapshot(night: night(json:
            #"[{"start":100,"end":700,"stage":"light"},{"start":100,"end":700,"stage":"light"}]"#))
        XCTAssertEqual(value.seconds(for: .light), 600)
        XCTAssertEqual(value.evidence?.efficiency, 1)
    }
    func testConsolidatedNightAndComparisonAgreeAfterBothBoundsAreEdited() throws {
        let block = CachedSleepSession(startTs: 100, endTs: 700, efficiency: 0.99,
            restingHr: nil, avgHrv: nil,
            stagesJSON: #"[{"start":0,"end":400,"stage":"light"},{"start":400,"end":460,"stage":"wake"},{"start":460,"end":900,"stage":"deep"}]"#)
        let merged = try XCTUnwrap(SleepModel.mergeDay([block], habitualMidsleepSec: nil, motionByStart: [:]))
        let analysis = SleepNightAnalysis(night: merged)
        XCTAssertEqual(merged.stages.asleep * 60, analysis.asleepSeconds)
        XCTAssertEqual(merged.stages.awake * 60, analysis.seconds(for: .awake))
        XCTAssertEqual(merged.session.efficiency, analysis.efficiency)
        XCTAssertEqual(merged.intervals.last?.end, 600)
        XCTAssertEqual(analysis.efficiency, 0.9)
    }

    func testConsolidatedNightDoesNotDoubleCountDuplicateOrConflictingRows() throws {
        let block = CachedSleepSession(startTs: 100, endTs: 700, efficiency: nil,
            restingHr: nil, avgHrv: nil,
            stagesJSON: #"[{"start":100,"end":700,"stage":"light"},{"start":100,"end":700,"stage":"light"},{"start":400,"end":460,"stage":"wake"}]"#)
        let merged = try XCTUnwrap(SleepModel.mergeDay([block], habitualMidsleepSec: nil, motionByStart: [:]))
        let analysis = SleepNightAnalysis(night: merged)
        XCTAssertEqual(merged.stages.asleep, 9)
        XCTAssertEqual(merged.stages.awake, 0)
        XCTAssertEqual(analysis.unknownSeconds, 60)
        XCTAssertNil(merged.session.efficiency)
        XCTAssertNil(analysis.efficiency)
    }

    func testTotalsOnlyEfficiencyUsesSameWholeWindowAsTimedData() {
        let complete = SleepNightAnalysis(night: night(json: #"{"light":8,"awake":2}"#,
            stages: Stages(awake: 2, light: 8, deep: 0, rem: 0)))
        XCTAssertEqual(complete.efficiency, 0.8)
        let incomplete = SleepNightAnalysis(night: night(json: #"{"light":7,"awake":2}"#,
            stages: Stages(awake: 2, light: 7, deep: 0, rem: 0)))
        XCTAssertNil(incomplete.efficiency)
        XCTAssertTrue(incomplete.intervals.isEmpty)
    }

    func testConsolidatedGapDoesNotBecomeAnAwakening() throws {
        let first = CachedSleepSession(startTs: 100, endTs: 400, efficiency: nil,
            restingHr: nil, avgHrv: nil, stagesJSON: #"[{"start":100,"end":400,"stage":"light"}]"#)
        let second = CachedSleepSession(startTs: 460, endTs: 700, efficiency: nil,
            restingHr: nil, avgHrv: nil, stagesJSON: #"[{"start":460,"end":700,"stage":"deep"}]"#)
        let merged = try XCTUnwrap(SleepModel.mergeDay([first, second], habitualMidsleepSec: nil, motionByStart: [:]))
        let analysis = SleepNightAnalysis(night: merged)
        XCTAssertEqual(merged.stages.asleep, 9)
        XCTAssertEqual(analysis.unknownSeconds, 60)
        XCTAssertEqual(merged.stages.awake, 0)
        XCTAssertEqual(analysis.evidence?.wakeBouts.count, 0)
        XCTAssertNil(merged.session.efficiency)
    }

}

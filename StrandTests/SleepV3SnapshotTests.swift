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
        XCTAssertNil(impossible.unknownSeconds)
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
        XCTAssertEqual(value.unknownSeconds, 300)
        XCTAssertEqual(evidence.classifiedSeconds, 300)
        XCTAssertTrue(evidence.wakeBouts.isEmpty)
        XCTAssertNil(evidence.efficiency)
    }

    func testImportedTotalsExceedingWindowByOneSecondAreUnavailable() {
        let value = SleepV3Snapshot(night: night(json: #"{"light":10}"#,
            stages: Stages(awake: 1.0 / 60, light: 10, deep: 0, rem: 0)))
        XCTAssertNil(value.stages)
        XCTAssertNil(value.unknownSeconds)
    }

    func testOverlappingDuplicateStagesAreNotDoubleCounted() {
        let value = SleepV3Snapshot(night: night(json:
            #"[{"start":100,"end":700,"stage":"light"},{"start":100,"end":700,"stage":"light"}]"#))
        XCTAssertEqual(value.seconds(for: .light), 600)
        XCTAssertEqual(value.evidence?.efficiency, 1)
    }
}

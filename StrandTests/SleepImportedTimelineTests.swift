import XCTest
import WhoopStore
import StrandDesign
import StrandAnalytics
#if os(iOS)
@testable import NOOPiOS
#else
@testable import Strand
#endif

final class SleepImportedTimelineTests: XCTestCase {
    @MainActor
    func testRepeatedImportedBedEditsUseTheLastSavedWindowAndKeepTheDetectedKey() async throws {
        let store = try await WhoopStore.inMemory()
        let device = "my-whoop"
        try await store.upsertDevice(id: device, mac: nil, name: "WHOOP")
        let start = 1_700_000_000, end = start + 8 * 3_600
        var row = CachedSleepSession(startTs: start, endTs: end, efficiency: nil,
                                     restingHr: nil, avgHrv: nil, stagesJSON: #"{"light":420,"awake":60}"#)
        _ = try await store.upsertSleepSessions([row], deviceId: device)
        let repo = Repository(deviceId: device, store: store)

        // Move bedtime, save without changes, adjust wake only, then restore the original bounds.
        for (bed, wake, awakeMinutes) in [(start + 1_800, end, 30), (start + 1_800, end, 30),
                                          (start + 1_800, end - 300, 25), (start, end, 60)] {
            await repo.editSleepTimes(detectedStartTs: row.startTs,
                                      oldStartTs: row.effectiveStartTs, oldEndTs: row.endTs,
                                      storedStagesJSON: row.stagesJSON, newStartTs: bed, newEndTs: wake)
            let rows = try await store.sleepSessions(deviceId: device, from: start - 1, to: end + 1, limit: 10)
            XCTAssertEqual(rows.count, 1)
            row = try XCTUnwrap(rows.first)
            XCTAssertEqual(row.startTs, start)
            XCTAssertEqual(row.effectiveStartTs, bed)
            XCTAssertEqual(row.endTs, wake)
            let minutes = try XCTUnwrap(SleepStageTotals.minutes(fromStagesJSON: row.stagesJSON))
            XCTAssertEqual(minutes.awake, Double(awakeMinutes))
            XCTAssertEqual(minutes.asleep, 420)
        }
    }

    func testNightHRStatsIgnoreInvalidValuesWithoutFillingGaps() throws {
        let stats = try XCTUnwrap(NightHRStats([48, 60, 72, 0, -1, .nan, .infinity, 400]))
        XCTAssertEqual(stats.mean, 60)
        XCTAssertEqual(stats.minimum, 48)
        XCTAssertEqual(stats.maximum, 72)
        XCTAssertEqual(stats.count, 3)
        XCTAssertNil(NightHRStats([]))
        XCTAssertNil(NightHRStats([0, .nan]))
    }

    func testSingleNightHRReadingIsNotLost() throws {
        let stats = try XCTUnwrap(NightHRStats([57]))
        XCTAssertEqual(stats.mean, 57)
        XCTAssertEqual(stats.count, 1)
    }

    func testNightHRChartAndSummaryUseTheSameAcceptedMinutes() throws {
        let buckets = [
            HRBucket(ts: 0, bpm: 41, minBpm: 41, maxBpm: 41),
            HRBucket(ts: 100, bpm: 54, minBpm: 54, maxBpm: 54),
            HRBucket(ts: 160, bpm: 95, minBpm: 95, maxBpm: 95, conf: 0.2),
            HRBucket(ts: 220, bpm: .nan, minBpm: 0, maxBpm: 0),
            HRBucket(ts: 280, bpm: 62, minBpm: 62, maxBpm: 62, conf: 0.3),
            HRBucket(ts: 340, bpm: 42, minBpm: 42, maxBpm: 42)
        ]
        let accepted = NightHRStats.acceptedBuckets(buckets, from: 100, to: 340)
        XCTAssertEqual(accepted.map(\.ts), [100, 280])
        let summary = try XCTUnwrap(NightHRStats(accepted.map(\.bpm)))
        XCTAssertEqual(summary.mean, 58)
        XCTAssertEqual(summary.count, 2)
        XCTAssertFalse(NightHRStats.areAdjacent(100, 280), "A rejected bucket must leave a gap")
        XCTAssertTrue(NightHRStats.areAdjacent(100, 160))
    }

    func testEditedOnsetRetainsFirstPartialMinuteWithoutIncludingEarlierSamples() {
        // The SQL read starts at 100, but its minute bucket is timestamped 60.
        // The partial minute belongs on the chart and in the summary.
        let buckets = [HRBucket(ts: 60, bpm: 54, minBpm: 54, maxBpm: 54),
                       HRBucket(ts: 120, bpm: 57, minBpm: 57, maxBpm: 57)]
        XCTAssertEqual(NightHRStats.acceptedBuckets(buckets, from: 100, to: 160).map(\.ts), [60, 120])
        XCTAssertEqual(NightHRStats.acceptedBuckets(buckets, from: 120, to: 160).map(\.ts), [120])
    }

    func testSelectedNightVitalsIgnoreLaterNap() {
        let start = 1_700_000_000
        let main = CachedSleepSession(startTs: start, endTs: start + 28_800,
                                      efficiency: 0.9, restingHr: 52, avgHrv: 64,
                                      stagesJSON: #"{"light":240,"deep":90,"rem":90,"awake":60}"#)
        let nap = CachedSleepSession(startTs: start + 50_400, endTs: start + 54_000,
                                     efficiency: 0.8, restingHr: 99, avgHrv: 1,
                                     stagesJSON: #"{"light":45,"deep":10,"rem":0,"awake":5}"#)
        let night = Night(session: main,
                          stages: Stages(awake: 60, light: 240, deep: 90, rem: 90),
                          sourceBlocks: [main, nap])

        let vitals = NightDetailCard.selectedVitals(for: night)

        XCTAssertEqual(vitals.restingHr, 52)
        XCTAssertEqual(vitals.avgHrv, 64)
    }

    func testImportedTotalsCannotImplyWhenStagesOccurred() {
        let session = CachedSleepSession(startTs: 1_700_000_000, endTs: 1_700_028_800,
                                         efficiency: 0.9, restingHr: nil, avgHrv: nil,
                                         stagesJSON: #"{"light":240,"deep":90,"rem":90,"awake":60}"#,
                                         userEdited: false, startTsAdjusted: nil)
        var night = Night(session: session, stages: Stages(awake: 60, light: 240, deep: 90, rem: 90))
        XCTAssertEqual(night.stages.asleep, 420)
        XCTAssertTrue(night.intervals.isEmpty, "Imported totals have no timing for a hypnogram")

        let measured = SleepInterval(stage: .deep, start: 3_600, end: 5_400)
        night.realSegments = [measured]
        XCTAssertEqual(night.intervals.count, 1)
        XCTAssertEqual(night.intervals[0].start, measured.start)
    }

    func testBridgeWithoutStageSamplesStaysUnknown() throws {
        let start = 1_700_000_000
        let first = CachedSleepSession(startTs: start, endTs: start + 7_200,
                                       efficiency: nil, restingHr: nil, avgHrv: nil,
                                       stagesJSON: #"{"light":120}"#)
        let second = CachedSleepSession(startTs: start + 7_500, endTs: start + 14_700,
                                        efficiency: nil, restingHr: nil, avgHrv: nil,
                                        stagesJSON: #"{"light":120}"#)
        let night = try XCTUnwrap(SleepModel.mergeDay([first, second],
                                                       habitualMidsleepSec: nil, motionByStart: [:]))
        XCTAssertEqual(night.sourceBlocks.count, 2)
        XCTAssertEqual(night.stages.awake, 0)
        XCTAssertTrue(night.intervals.isEmpty, "A five-minute data gap is not measured awake time")
    }
}

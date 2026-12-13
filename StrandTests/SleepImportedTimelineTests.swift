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
            await repo.editSleepTimes(session: row, newStartTs: bed, newEndTs: wake)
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

    @MainActor
    func testEditingSelectedImportCannotChangeComputedNightWithSameOnset() async throws {
        let store = try await WhoopStore.inMemory()
        let active = "my-whoop", computed = active + "-noop"
        let start = 1_700_000_000, end = start + 8 * 3_600
        for source in [active, computed] {
            try await store.upsertDevice(id: source, mac: nil, name: "WHOOP")
            let session = CachedSleepSession(startTs: start, endTs: end, efficiency: nil, restingHr: nil,
                                             avgHrv: nil, stagesJSON: source == active ? #"{"light":420,"awake":60}"# : nil)
            _ = try await store.upsertSleepSessions([session], deviceId: source)
        }
        func rows(_ id: String) async throws -> [CachedSleepSession] {
            try await store.sleepSessions(deviceId: id, from: start - 1, to: end + 1, limit: 10)
        }
        let imported = try await rows(active)
        let original = try await rows(computed)
        let merged = SleepMerge.merge(imported: imported, computed: original, endDay: { _ in "2023-11-15" })
        let selected = try XCTUnwrap(merged.first)
        XCTAssertEqual(selected.deviceId, active)
        XCTAssertEqual(original.count, 1)

        let repo = Repository(deviceId: active, store: store)
        await repo.editSleepTimes(session: selected, newStartTs: start + 600, newEndTs: end)
        let saved = try await rows(active)
        XCTAssertEqual(saved.first?.effectiveStartTs, start + 600)
        let untouched = try await rows(computed)
        XCTAssertEqual(untouched, original)

        // The row disappeared while its editor was open. Never retry under the other owner.
        _ = try await store.deleteSleepSession(deviceId: active, startTs: start)
        await repo.editSleepTimes(session: selected, newStartTs: start + 900, newEndTs: end)
        let afterRemoval = try await rows(computed)
        XCTAssertEqual(afterRemoval, original)
    }

    @MainActor
    func testSameOnsetDeleteAndUndoAreBoundToSelectedOwner() async throws {
        let key = Repository.dismissedSleepDefaultsKey
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: key)
        defer { if let previous { defaults.set(previous, forKey: key) } else { defaults.removeObject(forKey: key) } }
        let store = try await WhoopStore.inMemory()
        let imported = "my-whoop", computed = imported + "-noop"
        let start = 1_700_000_000, end = start + 28_800
        let marker = DismissedSleepSpans.token(startTs: start, endTs: end)
        let otherMarker = DismissedSleepSpans.token(startTs: start - 86_400, endTs: end - 86_400)
        defaults.set([otherMarker], forKey: key)
        for id in [imported, computed] {
            try await store.upsertDevice(id: id, mac: nil, name: "WHOOP")
            let row = CachedSleepSession(startTs: start, endTs: end, efficiency: 0.8,
                                         restingHr: 52, avgHrv: 60,
                                         stagesJSON: id == imported ? #"{"light":420,"awake":60}"# : nil,
                                         userEdited: id == computed,
                                         startTsAdjusted: id == computed ? start + 60 : nil)
            _ = try await store.upsertSleepSessions([row], deviceId: id)
            _ = try await store.persistSessionMotion(deviceId: id, sessionStart: start, motionEpochs: [0.1, 0.3])
            _ = try await store.persistSessionSleepState(deviceId: id, sessionStart: start, states: [1, 3])
        }
        let repo = Repository(deviceId: imported, store: store)
        func record(_ id: String) async throws -> SleepDeletionRecord? {
            try await store.sleepDeletionRecord(deviceId: id, startTs: start)
        }
        let importedRecord = try await record(imported)
        let computedRecord = try await record(computed)
        let first = try XCTUnwrap(importedRecord)
        let second = try XCTUnwrap(computedRecord)
        for target in [first, second] {
            let neighbor = target.ownerDeviceId == imported ? second : first
            let result = await repo.deleteSleepSession(session: target.session)
            let snapshot = try XCTUnwrap(result)
            XCTAssertEqual(snapshot.ownerDeviceId, target.ownerDeviceId)
            let missing = try await record(target.ownerDeviceId)
            let surviving = try await record(neighbor.ownerDeviceId)
            XCTAssertNil(missing)
            XCTAssertEqual(surviving, neighbor)
            let markerList = defaults.stringArray(forKey: key) ?? []
            XCTAssertTrue(markerList.contains(marker), "Both an import and an edited recording can be re-detected")

            // A second request from the stale editor must neither remove the neighbor nor add a marker.
            let stale = await repo.deleteSleepSession(session: target.session)
            XCTAssertNil(stale)
            XCTAssertEqual(defaults.stringArray(forKey: key), markerList)
            let restored = await repo.undoDeleteSleepSession(snapshot)
            XCTAssertTrue(restored)
            let actual = try await record(target.ownerDeviceId)
            XCTAssertEqual(actual, target)
            XCTAssertEqual(defaults.stringArray(forKey: key), [otherMarker])
        }
        // A marker that existed before this delete is not owned by its Undo.
        defaults.set([otherMarker, marker], forKey: key)
        let result = await repo.deleteSleepSession(session: first.session)
        let snapshot = try XCTUnwrap(result)
        XCTAssertFalse(snapshot.addedTombstone)
        let restored = await repo.undoDeleteSleepSession(snapshot)
        XCTAssertTrue(restored)
        XCTAssertEqual(defaults.stringArray(forKey: key), [otherMarker, marker])
    }

    @MainActor
    func testUndoCannotOverwriteReplacementOrLiftItsMarker() async throws {
        let key = Repository.dismissedSleepDefaultsKey
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: key)
        defer { if let previous { defaults.set(previous, forKey: key) } else { defaults.removeObject(forKey: key) } }
        defaults.set([String](), forKey: key)
        let store = try await WhoopStore.inMemory()
        let id = "my-whoop", start = 1_700_000_000, end = start + 28_800
        try await store.upsertDevice(id: id, mac: nil, name: "WHOOP")
        let original = CachedSleepSession(startTs: start, endTs: end, efficiency: nil,
                                          restingHr: nil, avgHrv: nil, stagesJSON: nil)
        _ = try await store.upsertSleepSessions([original], deviceId: id)
        let repo = Repository(deviceId: id, store: store)
        let record = try await store.sleepDeletionRecord(deviceId: id, startTs: start)
        let selected = try XCTUnwrap(record)
        let result = await repo.deleteSleepSession(session: selected.session)
        let snapshot = try XCTUnwrap(result)
        let replacement = CachedSleepSession(startTs: start, endTs: end + 300, efficiency: nil,
                                             restingHr: nil, avgHrv: nil, stagesJSON: nil, userEdited: true)
        _ = try await store.upsertSleepSessions([replacement], deviceId: id)
        let before = try await store.sleepDeletionRecord(deviceId: id, startTs: start)
        XCTAssertEqual(before?.session.endTs, end + 300)
        let staleDelete = await repo.deleteSleepSession(session: selected.session)
        XCTAssertNil(staleDelete)
        let afterDelete = try await store.sleepDeletionRecord(deviceId: id, startTs: start)
        XCTAssertEqual(afterDelete, before)
        let restored = await repo.undoDeleteSleepSession(snapshot)
        XCTAssertFalse(restored)
        let after = try await store.sleepDeletionRecord(deviceId: id, startTs: start)
        XCTAssertEqual(before, after)
        XCTAssertEqual(defaults.stringArray(forKey: key), [DismissedSleepSpans.token(startTs: start, endTs: end)])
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

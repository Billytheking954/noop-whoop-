import XCTest
import WhoopStore
#if os(iOS)
@testable import NOOPiOS
#else
@testable import Strand
#endif

/// The sleep habits every day is scored against are learned from finished nights only, so the night still
/// being synced cannot change them pass after pass and drop the whole day cache.
@MainActor
final class HabitualSleepFinishedNightsTests: XCTestCase {
    func testTonightsGrowingSessionIsNotLearnedFrom() async throws {
        let store = try await WhoopStore.inMemory()
        let midnight = 1_789_603_200   // 2026-09-17 00:00 UTC
        let nights = (1...5).map { back in
            CachedSleepSession(startTs: midnight - back * 86_400 + 3_600, endTs: midnight - back * 86_400 + 30_600,
                               efficiency: 0.9, restingHr: 55, avgHrv: 80, stagesJSON: nil)
        }
        _ = try await store.upsertSleepSessions(nights, deviceId: "my-whoop-noop")
        func learn() async -> (Int?, [Double]) {
            await IntelligenceEngine.computeHabitualSleep(
                store: store, importedId: "my-whoop", computedId: "my-whoop-noop",
                windowStart: midnight - 30 * 86_400, windowEnd: midnight + 86_400,
                finishedBefore: midnight, offsetSec: 0)
        }
        let before = await learn()

        // Tonight, first synced to 04:00, then again once it reached 09:30.
        for end in [midnight + 14_400, midnight + 34_200] {
            _ = try await store.upsertSleepSessions(
                [CachedSleepSession(startTs: midnight + 1_800, endTs: end, efficiency: 0.95, restingHr: 54,
                                    avgHrv: 85, stagesJSON: nil)], deviceId: "my-whoop-noop")
            let now = await learn()
            XCTAssertEqual(now.0, before.0)
            XCTAssertEqual(now.1, before.1)
        }
        XCTAssertEqual(before.1.count, 5)
    }
    func testHistoryUsesRecordedStagesAndNeverGuessesMissingSleep() async throws {
        let store = try await WhoopStore.inMemory()
        let midnight = 1_789_603_200
        func night(_ back: Int, efficiency: Double?, stages: String?) -> CachedSleepSession {
            let start = midnight - back * 86_400 + 3_600
            return CachedSleepSession(startTs: start, endTs: start + 10_800, efficiency: efficiency,
                restingHr: nil, avgHrv: nil, stagesJSON: stages)
        }
        let nights = [
            night(1, efficiency: 0.1, stages: #"{"light":120,"awake":60}"#),
            night(2, efficiency: 0.99, stages: #"{"light":60}"#),
            night(3, efficiency: nil, stages: nil),
            night(4, efficiency: 0.8, stages: nil)
        ]
        _ = try await store.upsertSleepSessions(nights, deviceId: "my-whoop-noop")
        let result = await IntelligenceEngine.computeHabitualSleep(
            store: store, importedId: "my-whoop", computedId: "my-whoop-noop",
            windowStart: midnight - 30 * 86_400, windowEnd: midnight,
            finishedBefore: midnight, offsetSec: 0)
        XCTAssertEqual(result.nightlyHours.count, 2)
        XCTAssertEqual(result.nightlyHours.first ?? 0, 2.4, accuracy: 0.000001,
                       "Retain explicitly stored legacy efficiency when stage data is absent")
        XCTAssertEqual(result.nightlyHours.last ?? 0, 2, accuracy: 0.000001,
                       "Use recorded stages instead of a stale efficiency; missing data is not 90% sleep")
    }

    func testIncompleteLongestNightCannotFallBackToAnUnrelatedNap() async throws {
        let store = try await WhoopStore.inMemory()
        let midnight = 1_789_603_200
        let start = midnight - 86_400 + 3_600
        let main = CachedSleepSession(startTs: start, endTs: start + 21_600, efficiency: nil,
            restingHr: nil, avgHrv: nil, stagesJSON: #"{"light":60}"#)
        let nap = CachedSleepSession(startTs: start + 43_200, endTs: start + 46_800, efficiency: 1,
            restingHr: nil, avgHrv: nil, stagesJSON: #"{"light":60}"#)
        _ = try await store.upsertSleepSessions([main, nap], deviceId: "my-whoop-noop")
        let result = await IntelligenceEngine.computeHabitualSleep(
            store: store, importedId: "my-whoop", computedId: "my-whoop-noop",
            windowStart: midnight - 30 * 86_400, windowEnd: midnight,
            finishedBefore: midnight, offsetSec: 0)
        XCTAssertTrue(result.nightlyHours.isEmpty)
    }

}

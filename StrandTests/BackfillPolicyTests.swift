import XCTest
import WhoopProtocol
#if os(iOS)
@testable import NOOPiOS
#else
@testable import Strand
#endif

/// `BackfillPolicy` rate-limiter, incl. the empty-streak backoff that stops an off-wrist / not-banking
/// strap from being re-offloaded every event floor (#77/#120/#216). Pure value logic, no CoreBluetooth seam.
final class BackfillPolicyTests: XCTestCase {
    private let fe = BackfillPolicy.eventFloorSeconds      // 90
    private let fp = BackfillPolicy.periodicFloorSeconds   // 900

    func testOnlyPromptsGesturesAndAlarmFiringsCanExpediteHistory() {
        let schema = loadSchema()
        // Both wrist edges, double tap, both alarm firings and HIGH_FREQ_SYNC_PROMPT.
        let expedited: Set<Int> = [9, 10, 14, 57, 58, 96]
        for number in 0...255 {
            let event = schema.enumName("EventNumber", number)
            XCTAssertEqual(BackfillPolicy.shouldRequestSync(forLiveEvent: event),
                           expedited.contains(number), event)
        }
    }

    @MainActor
    func testLiveStatusUpdatesDoNotRequestHistoryOrConsumeTheNextPrompt() async {
        for family in DeviceFamily.allCases {
            let live = LiveState()
            let router = FrameRouter(state: live)
            router.family = family
            var requests = 0
            router.onSyncTrigger = { requests += 1 }

            func event(_ number: UInt8) -> [UInt8] {
                var payload = [UInt8](repeating: 0, count: 20)
                if number == 3 {
                    // BATTERY_LEVEL: 499 tenths of a percent, 3833 mV.
                    payload[10...11] = [0xf3, 0x01]
                    payload[14...15] = [0xf9, 0x0e]
                }
                switch family {
                case .whoop4: return frameFromPayload(payload, type: 48, cmd: number)
                case .whoop5: return puffinCommandFrame(cmd: number, seq: 0, payload: payload, type: 48)
                }
            }

            router.handle(frame: event(3))
            XCTAssertEqual(live.batteryPct, 49.9)
            XCTAssertEqual(live.batteryMv, 3833)
            router.handle(frame: event(63))
            XCTAssertEqual(live.lastEvent, "EXTENDED_BATTERY_INFORMATION(63)")
            router.handle(frame: event(7))
            XCTAssertEqual(live.charging, true)
            router.handle(frame: event(8))
            XCTAssertEqual(live.charging, false)
            router.handle(frame: event(23))
            XCTAssertTrue(live.bonded)
            XCTAssertEqual(requests, 0, "\(family) status events requested history")

            var damaged = event(96)
            damaged[damaged.count - 1] ^= 1
            router.handle(frame: damaged)
            XCTAssertEqual(requests, 0, "Rejected frames cannot request history")
            router.handle(frame: event(96))
            XCTAssertEqual(requests, 1, "\(family) sync prompt must still reach the rate limiter")
        }
    }

    func testClockCorrectionDoesNotBlockHistoryOrBypassStrapClockVeto() {
        for trigger in [BackfillTrigger.periodic, .strap, .foreground, .connect] {
            XCTAssertTrue(BackfillPolicy.shouldRun(trigger: trigger, now: 100, lastBackfillAt: 3600))
            XCTAssertFalse(BackfillPolicy.shouldRun(trigger: trigger, now: 101, lastBackfillAt: 100))
        }
        for last in [nil, 3600, Double.nan] {
            XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .periodic, now: 100,
                                                    lastBackfillAt: last, clockUntrusted: true))
        }
    }

    func testFirstSyncAlwaysRuns() {
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .periodic, now: 1000, lastBackfillAt: nil))
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: nil))
    }

    func testManualAlwaysRunsRegardlessOfFloorOrStreak() {
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .manual, now: 1000, lastBackfillAt: 999, emptyStreak: 99))
    }

    // #364: the expedited auto-continue is deliberately un-floored like .manual — it must run even
    // immediately after the previous backfill (a 60s session just ended). Its runaway protection lives in
    // BLEManager's consecutive-cap + trim spin-detector, NOT in this policy, so the floor must NOT block it.
    func testAutoContinueAlwaysRunsRegardlessOfFloorOrStreak() {
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .autoContinue, now: 1000, lastBackfillAt: 999, emptyStreak: 99))
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .autoContinue, now: 1000, lastBackfillAt: 1000))
    }

    func testBaselineFloors() {
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: 1000 - fe + 1))
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: 1000 - fe))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .periodic, now: 10000, lastBackfillAt: 10000 - fp + 1))
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .periodic, now: 10000, lastBackfillAt: 10000 - fp))
    }

    func testEmptyStreakBacksOffStrap() {
        // 200s elapsed: passes at baseline (floor 90), blocked once the 4x cap applies (floor 360).
        let last = 1000.0 - 200
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: last, emptyStreak: 0))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: last, emptyStreak: 5))
    }

    func testBackoffIsGraduatedThenCapped() {
        // streak 3 → 2x floor (180s): 100s elapsed passes at baseline, blocked at 2x.
        let last = 1000.0 - 100
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: last, emptyStreak: 0))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: last, emptyStreak: 3))
        // cap holds: a huge streak never stretches beyond 4x (floor 360); 360s elapsed still passes.
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .strap, now: 1000, lastBackfillAt: 1000 - fe * 4, emptyStreak: 99))
    }

    func testBackoffNeverDelaysConnectOrForeground() {
        let last = 1000 - fe   // exactly at the baseline event floor
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .connect, now: 1000, lastBackfillAt: last, emptyStreak: 99))
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .foreground, now: 1000, lastBackfillAt: last, emptyStreak: 99))
    }

    // MARK: - #160: future-dated clock backoff

    /// #160: a future-dated-clock strap's recurring automatic offloads are SKIPPED ENTIRELY (not just
    /// throttled) — each ~60s offload starves the WHOOP4 realtime-HR re-arm, and #1012 won't trust the
    /// range anyway. `.strap` never runs while `clockUntrusted`, no matter how long since the last pass.
    func testClockUntrustedSkipsStrapEntirely() {
        // A huge elapsed that would trivially pass every floor: still skipped when the clock is untrusted.
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .strap, now: 1_000_000, lastBackfillAt: 0,
                                                emptyStreak: 0, clockUntrusted: false))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .strap, now: 1_000_000, lastBackfillAt: 0,
                                                emptyStreak: 0, clockUntrusted: true))
    }

    func testClockUntrustedSkipsPeriodicEntirely() {
        XCTAssertTrue (BackfillPolicy.shouldRun(trigger: .periodic, now: 1_000_000, lastBackfillAt: 0,
                                                clockUntrusted: false))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .periodic, now: 1_000_000, lastBackfillAt: 0,
                                                clockUntrusted: true))
    }

    /// The skip is independent of `emptyStreak`: a clock-untrusted strap that is ALSO banking real rows
    /// (emptyStreak 0) is skipped just the same as one with a long empty streak.
    func testClockUntrustedSkipRegardlessOfEmptyStreak() {
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .strap, now: 1_000_000, lastBackfillAt: 0,
                                                emptyStreak: 0, clockUntrusted: true))
        XCTAssertFalse(BackfillPolicy.shouldRun(trigger: .periodic, now: 1_000_000, lastBackfillAt: 0,
                                                emptyStreak: 99, clockUntrusted: true))
    }

    /// clockUntrusted must never delay a user- or connection-driven sync — the .connect pass is exactly
    /// how a self-corrected clock gets picked up again after the automatic triggers were skipped.
    func testClockUntrustedNeverDelaysConnectForegroundManualOrAutoContinue() {
        let last = 1000 - fe
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .connect, now: 1000, lastBackfillAt: last, clockUntrusted: true))
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .foreground, now: 1000, lastBackfillAt: last, clockUntrusted: true))
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .manual, now: 1000, lastBackfillAt: 999, clockUntrusted: true))
        XCTAssertTrue(BackfillPolicy.shouldRun(trigger: .autoContinue, now: 1000, lastBackfillAt: 999, clockUntrusted: true))
    }
}

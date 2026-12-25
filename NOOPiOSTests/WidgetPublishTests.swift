import XCTest
import WhoopStore
@testable import NOOPiOS

@MainActor
final class WidgetPublishTests: XCTestCase {
    func testCurrentEffortAndVitalsDoNotFollowCarriedRecovery() {
        func row(_ day: String, recovery: Double?, strain: Double, hrv: Double?, rhr: Int?) -> DailyMetric {
            DailyMetric(day: day, totalSleepMin: nil, efficiency: nil, deepMin: nil,
                        remMin: nil, lightMin: nil, disturbances: nil, restingHr: rhr,
                        avgHrv: hrv, recovery: recovery, strain: strain, exerciseCount: nil)
        }
        let prior = row("2026-12-01", recovery: 65, strain: 80, hrv: 50, rhr: 54)
        let today = row("2026-12-02", recovery: nil, strain: 12, hrv: 44, rhr: nil)
        let fields = WidgetSnapshot.dailyFields(days: [prior, today], logical: today.day, local: today.day)
        XCTAssertEqual(fields.recovery, 65)
        XCTAssertEqual(fields.strain, 12)
        XCTAssertEqual(fields.hrv, 44)
        XCTAssertEqual(fields.restingHr, 54)
        XCTAssertNil(WidgetSnapshot.dailyFields(days: [prior], logical: today.day, local: today.day).strain)
        XCTAssertNil(WidgetSnapshot.roundedReading(.infinity))
        XCTAssertNil(WidgetSnapshot.roundedReading(.nan))
        XCTAssertNil(WidgetSnapshot.roundedReading(.greatestFiniteMagnitude))
    }

    func testRespiratoryCarrySkipsMissingNightsAndExpiresAfterSevenDays() {
        let first = DailyMetric(day: "2026-12-01", totalSleepMin: nil, efficiency: nil, deepMin: nil,
                                remMin: nil, lightMin: nil, disturbances: nil, restingHr: nil,
                                avgHrv: nil, recovery: nil, strain: nil, exerciseCount: nil, respRateBpm: 14)
        let next = DailyMetric(day: "2026-12-02", totalSleepMin: nil, efficiency: nil, deepMin: nil,
                               remMin: nil, lightMin: nil, disturbances: nil, restingHr: 57,
                               avgHrv: nil, recovery: 75, strain: nil, exerciseCount: nil)
        XCTAssertEqual(Repository.lastRespDay(days: [first, next], todayKey: "2026-12-08")?.respRateBpm, 14)
        XCTAssertNil(Repository.lastRespDay(days: [first, next], todayKey: "2026-12-09"))
    }

    func testRestRejectsFutureAndStaleNights() {
        let series = [("2026-12-01", 67.0), ("2026-12-06", 90.0)]
        XCTAssertEqual(TodayView.restScoreForDay(series, day: "2026-12-03", isToday: true), 67)
        XCTAssertNil(TodayView.restScoreForDay(series, day: "2026-12-03", isToday: false))
        XCTAssertNil(TodayView.restScoreForDay(series, day: "2026-12-04", isToday: true))
    }

    func testLiveUpdatesRebuildAtLocalFourAcrossSpringClockChange() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let boundary = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-08T08:00:00Z"))
        let before = WidgetSnapshot(recovery: 70, bpm: 60, batteryPct: 80, bonded: true,
                                    updated: boundary.addingTimeInterval(-60))
        XCTAssertFalse(WidgetSnapshot.liveUpdateRequiresFullBuild(previous: before,
            now: boundary.addingTimeInterval(-1), calendar: calendar))
        XCTAssertTrue(WidgetSnapshot.liveUpdateRequiresFullBuild(previous: before, now: boundary, calendar: calendar))
    }

    func testChangedLiveSnapshotPersistsWithoutWakingUnrelatedWidgets() {
        let before = WidgetSnapshot(recovery: 70, bpm: 60, batteryPct: 80, bonded: true, updated: Date())
        var after = before; after.bpm = 61
        let oldKinds = WidgetSnapshot.installedGlanceWidgetKinds
        defer { WidgetSnapshot.installedGlanceWidgetKinds = oldKinds }
        for installed in [Set<String>(), Set(["HeartRateWidget"])] {
            WidgetSnapshot.installedGlanceWidgetKinds = installed
            var saves = 0; var kinds: [String] = []
            WidgetSnapshot.saveAndReloadIfChanged(after, previous: before,
                persist: { value, _ in saves += 1; XCTAssertEqual(value.bpm, 61) },
                reload: { kinds.append($0) })
            XCTAssertEqual(saves, 1, "Keep data fresh even with no installed glance widget")
            XCTAssertEqual(Set(kinds), installed)
            XCTAssertFalse(kinds.contains("TravelWidget"))
            XCTAssertFalse(kinds.contains("CoachBriefWidget"))
        }
        WidgetSnapshot.installedGlanceWidgetKinds = nil
        var kinds: [String] = []
        WidgetSnapshot.saveAndReloadIfChanged(after, previous: before, persist: { _, _ in }, reload: { kinds.append($0) })
        XCTAssertEqual(Set(kinds), ["NOOPWidget", "HeartRateWidget", "StressWidget"])
        kinds.removeAll()
        WidgetSnapshot.saveAndReloadIfChanged(after, previous: after, persist: { _, _ in }, reload: { kinds.append($0) })
        XCTAssertTrue(kinds.isEmpty, "Unchanged content must not ask for new timelines")
    }
}

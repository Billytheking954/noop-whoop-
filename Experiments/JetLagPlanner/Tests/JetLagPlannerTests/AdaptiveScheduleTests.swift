import Foundation
import XCTest
@testable import JetLagPlanner

final class AdaptiveScheduleTests: XCTestCase {
    func test459CaffeineNeverRemovesBothKindsAndArchivedAdvice() throws {
        let now = date("2026-12-23T07:00:00Z")
        var enabled = settings(); enabled.usesCaffeine = true
        var document = try TravelDocument(timeline: timeline(), settings: enabled, sleeps: records(now: now))
        try document.recalculate(now: now)
        XCTAssertTrue(document.plan!.advice.contains { $0.kind == .avoidCaffeine })
        document.history = document.plan!.advice.filter { $0.kind == .avoidCaffeine }
        document.history = Array(document.history.prefix(200))
        document.settings.usesCaffeine = false
        try document.recalculate(now: now)
        XCTAssertFalse((document.plan!.advice + document.history).contains { $0.kind == .caffeine || $0.kind == .avoidCaffeine })
        XCTAssertFalse(TravelDelivery.reminders(plan: document.plan!, now: now, otherPendingCount: 0).contains {
            $0.advice.kind == .caffeine || $0.advice.kind == .avoidCaffeine
        })
    }

    func test459PracticalScheduleUsesSingleClockAndNeverPlansMealsOrWakeDuringSleep() throws {
        let now = date("2026-12-23T07:00:00Z"), journey = try timeline()
        var preferences = settings(); preferences.usesCaffeine = false
        let plan = try AdaptiveSchedule.make(timeline: journey, settings: preferences, sleeps: records(now: now), now: now)
        for kind in [TravelAdvice.Kind.stayAwake, .breakfast, .lunch, .dinner, .hydration, .sleepPreparation] {
            XCTAssertTrue(plan.advice.contains { $0.kind == kind })
        }
        let sleep = plan.advice.filter { $0.kind == .sleep || $0.kind == .rest }
        let boundaries = journey.itinerary.flights.flatMap { [$0.departure.instant, $0.arrival.instant] }
        for item in plan.advice {
            XCTAssertEqual(item.zoneIdentifier, TravelTimelineClock.zone(at: item.start, in: journey).zone.identifier)
            XCTAssertNotNil(TravelWidgetSnapshot.context(for: item, in: journey))
            XCTAssertFalse(boundaries.contains { item.start < $0 && $0 < item.end })
            if [.stayAwake, .breakfast, .lunch, .dinner, .hydration, .sleepPreparation].contains(item.kind) {
                XCTAssertFalse(sleep.contains { overlaps(item, $0) })
            }
        }
        let oldZone = TravelAdvice(kind: .sleep, start: sleep[0].start, end: sleep[0].end, zoneIdentifier: "Pacific/Honolulu")
        let oldRest = TravelAdvice(kind: .rest, start: sleep[0].start, end: sleep[0].end, zoneIdentifier: sleep[0].zoneIdentifier)
        let display = TravelDayTimeline(timeline: journey, plan: plan, history: [oldZone, oldRest], now: now)
        XCTAssertFalse(display.advice.contains(oldRest), "Reclassified sleep must replace legacy rest without duplicate cards")
        XCTAssertFalse(display.advice.contains(oldZone), "Superseded clocks must not duplicate the current schedule")
        for reminder in TravelDelivery.reminders(plan: plan, now: now, otherPendingCount: 0) {
            XCTAssertEqual(reminder.fire, reminder.advice.start)
        }
        let inFlight = journey.itinerary.flights[0].departure.instant.addingTimeInterval(3600)
        let model = TravelDayTimeline(timeline: journey, plan: plan, now: inFlight)
        XCTAssertEqual(model.calendar.timeZone.identifier, journey.itinerary.flights[0].arrival.place.zone.identifier)
        XCTAssertEqual(model.selectedDate(nil, now: inFlight), model.calendar.startOfDay(for: inFlight))
    }

    func test459ScheduleGenerationPerformance() throws {
        let journey = try timeline(), now = date("2026-12-23T07:00:00Z")
        let preferences = settings(), sleeps = records(now: now)
        measure {
            _ = try! AdaptiveSchedule.make(timeline: journey, settings: preferences, sleeps: sleeps, now: now)
        }
    }

    private let utc = TimeZone(secondsFromGMT: 0)!
    private func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }
    private func place(_ zone: String) throws -> Place { try Place(id: zone, name: zone, zoneIdentifier: zone) }
    private func endpoint(_ zone: String, _ clock: LocalClock) throws -> DatedLocalTime {
        let p = try place(zone)
        return DatedLocalTime(instant: try clock.instant(at: p), place: p)
    }
    private func timeline(destination: String = "Asia/Manila", departure: String = "2026-12-25T20:00:00Z",
                          arrival: String = "2026-12-26T10:00:00Z") throws -> JourneyTimeline {
        let flight = try Flight(departure: .init(instant: date(departure), place: place("Europe/London")),
                                arrival: .init(instant: date(arrival), place: place(destination)))
        return try JourneyTimeline(itinerary: Itinerary(flights: [flight]))
    }
    private func records(now: Date, zone: String = "Europe/London", count: Int = 7) -> [TravelSleep] {
        (0..<count).reversed().map { n in
            let end = now.addingTimeInterval(-Double(n) * 86400)
            return TravelSleep(start: end.addingTimeInterval(-8 * 3600), end: end, zoneIdentifier: zone)
        }
    }
    private func settings(age: TravelAgeGroup = .adult) -> TravelSettings {
        TravelSettings(ageGroup: age, usesCaffeine: true, cautiousMode: false)
    }
    private func overlaps(_ a: TravelAdvice, _ b: TravelAdvice) -> Bool { a.start < b.end && b.start < a.end }

    func testReopeningDoesNotApplyAnotherDailyStepAndKeyIsStable() throws {
        let now = date("2026-12-23T07:00:00Z"), t = try timeline()
        let sleeps = records(now: now)
        let first = try AdaptiveSchedule.make(timeline: t, settings: settings(), sleeps: sleeps, now: now)
        let second = try AdaptiveSchedule.make(timeline: t, settings: settings(), sleeps: sleeps,
                                               now: now.addingTimeInterval(3600), previous: first)
        XCTAssertEqual(first, second)
        XCTAssertEqual(try ItineraryStore.encode(t), try ItineraryStore.encode(t))
    }

    func testUnknownMinorAndCautiousProfilesDoNotReceiveTimedLightOrCaffeineEncouragement() throws {
        let now = date("2026-12-23T07:00:00Z")
        for age in [TravelAgeGroup.unknown, .child, .teen] {
            var s = settings(age: age); s.sleepHours = max(8, age.minimumSleepHours)
            let plan = try AdaptiveSchedule.make(timeline: timeline(), settings: s, sleeps: records(now: now), now: now)
            XCTAssertFalse(plan.advice.contains { [.seekLight, .avoidLight, .caffeine].contains($0.kind) })
            XCTAssertTrue(plan.days.allSatisfy { $0.sleepHours >= age.minimumSleepHours && $0.shiftMinutes == 0 })
        }
        var s = settings(); s.cautiousMode = true
        let plan = try AdaptiveSchedule.make(timeline: timeline(), settings: s, sleeps: records(now: now), now: now)
        XCTAssertFalse(plan.timedLightAvailable)
        XCTAssertFalse(plan.advice.contains { $0.kind == .caffeine })
        XCTAssertTrue(plan.days.allSatisfy { abs($0.shiftMinutes) <= 30 })
    }

    func testOlderAdultUsesGentlerChangesWithoutAssumingLowerSleepNeed() throws {
        let now = date("2026-12-23T07:00:00Z")
        let plan = try AdaptiveSchedule.make(timeline: timeline(), settings: settings(age: .olderAdult),
                                             sleeps: records(now: now), now: now)
        XCTAssertTrue(plan.days.allSatisfy { abs($0.shiftMinutes) <= 30 && $0.sleepHours >= 8 })
        XCTAssertFalse(plan.advice.contains { $0.kind == .caffeine })
    }

    func testInadequateSleepIncreasesOpportunityWithoutMovingTicketTimes() throws {
        let now = date("2026-12-23T07:00:00Z"), t = try timeline()
        let short = records(now: now).map { TravelSleep(start: $0.end.addingTimeInterval(-5 * 3600), end: $0.end, zoneIdentifier: $0.zoneIdentifier) }
        let plan = try AdaptiveSchedule.make(timeline: t, settings: settings(), sleeps: short, now: now)
        XCTAssertTrue(plan.days.allSatisfy { $0.sleepHours == 8.5 })
        XCTAssertEqual(t.itinerary.flights.first!.departure.instant, date("2026-12-25T20:00:00Z"))
    }

    func testCaffeineNeverOverlapsSleepOrTheNextActualCutoffWhenShifting() throws {
        let now = date("2026-12-23T07:00:00Z")
        var s = settings(); s.sleepHours = 12
        let plan = try AdaptiveSchedule.make(timeline: timeline(destination: "America/New_York"), settings: s,
                                             sleeps: records(now: now), now: now)
        let blocked = plan.advice.filter { [.sleep, .rest, .avoidCaffeine].contains($0.kind) }
        for allowed in plan.advice where allowed.kind == .caffeine {
            XCTAssertFalse(blocked.contains { overlaps(allowed, $0) })
        }
    }

    func testBoardingLandingAndShortConnectionsAreNeverScheduledAsSleep() throws {
        let now = date("2026-12-23T07:00:00Z"), t = try timeline(destination: "Australia/Sydney")
        let flight = t.itinerary.flights[0]
        let plan = try AdaptiveSchedule.make(timeline: t, settings: settings(), sleeps: records(now: now), now: now)
        let buffers = [(flight.departure.instant.addingTimeInterval(-5400), flight.departure.instant.addingTimeInterval(3600)),
                       (flight.arrival.instant.addingTimeInterval(-3600), flight.arrival.instant.addingTimeInterval(5400))]
        for sleep in plan.advice where sleep.kind == .sleep || sleep.kind == .rest {
            for (lo, hi) in buffers { XCTAssertFalse(sleep.start < hi && lo < sleep.end) }
        }
    }

    func testLargeShiftUnknownZonesStaleAndVariableSleepWithholdTimedLight() throws {
        let now = date("2026-12-23T07:00:00Z")
        let large = try AdaptiveSchedule.make(timeline: timeline(destination: "Australia/Sydney"), settings: settings(),
                                              sleeps: records(now: now), now: now)
        XCTAssertFalse(large.timedLightAvailable)
        let unknown = records(now: now).map { TravelSleep(start: $0.start, end: $0.end) }
        for samples in [unknown, records(now: now.addingTimeInterval(-3 * 86400)),
                        records(now: now, count: 2)] {
            let p = try AdaptiveSchedule.make(timeline: timeline(destination: "Europe/Paris"), settings: settings(), sleeps: samples, now: now)
            XCTAssertFalse(p.timedLightAvailable)
        }
    }

    func testNewSleepAndSkippedAdviceRebuildFutureWithoutClaimingCompletedMeansAdapted() throws {
        let now = date("2026-12-23T07:00:00Z"), t = try timeline(destination: "Europe/Paris")
        let first = try AdaptiveSchedule.make(timeline: t, settings: settings(), sleeps: records(now: now), now: now)
        XCTAssertTrue(first.timedLightAvailable)
        let light = try XCTUnwrap(first.advice.first { $0.kind == .seekLight })
        let skipped = TravelFeedback(advice: light, outcome: .skipped, at: now)
        let paused = try AdaptiveSchedule.make(timeline: t, settings: settings(), sleeps: records(now: now), now: now,
                                               previous: first, feedback: [skipped])
        XCTAssertNotEqual(first.inputKey, paused.inputKey)
        XCTAssertFalse(paused.timedLightAvailable)
        let complete = TravelFeedback(advice: light, outcome: .completed, at: now)
        let completed = try AdaptiveSchedule.make(timeline: t, settings: settings(), sleeps: records(now: now), now: now,
                                                  previous: first, feedback: [complete])
        XCTAssertEqual(first.days, completed.days)
        let changed = records(now: now.addingTimeInterval(86400 + 3600))
        let rebuilt = try AdaptiveSchedule.make(timeline: t, settings: settings(), sleeps: changed,
                                                now: now.addingTimeInterval(86400 + 3600), previous: first)
        XCTAssertNotEqual(first.inputKey, rebuilt.inputKey)
        XCTAssertEqual(rebuilt.lastSleepEnd, changed.last!.end)
    }

    func testFlightDelayReplacesRecommendationsAndReminderIdentifiers() throws {
        let now = date("2026-12-25T07:00:00Z"), samples = records(now: now)
        let first = try AdaptiveSchedule.make(timeline: timeline(), settings: settings(), sleeps: samples, now: now)
        let delayed = try timeline(departure: "2026-12-26T08:00:00Z", arrival: "2026-12-26T22:00:00Z")
        let next = try AdaptiveSchedule.make(timeline: delayed, settings: settings(), sleeps: samples, now: now, previous: first)
        XCTAssertNotEqual(first.inputKey, next.inputKey)
        XCTAssertNotEqual(first.advice, next.advice)
        XCTAssertTrue(TravelDelivery.reminders(plan: next, now: now, otherPendingCount: 0).allSatisfy { reminder in
            next.advice.contains { $0.id == reminder.advice.id }
        })
    }

    func testReminderCapacityExcludesUnrelatedSlotsSleepAndPastTimes() throws {
        let now = date("2026-12-23T07:00:00Z")
        let p = try AdaptiveSchedule.make(timeline: timeline(destination: "Europe/Paris"), settings: settings(), sleeps: records(now: now), now: now)
        XCTAssertEqual(TravelDelivery.reminders(plan: p, now: now, otherPendingCount: 64).count, 0)
        XCTAssertLessThanOrEqual(TravelDelivery.reminders(plan: p, now: now, otherPendingCount: 59).count, 1)
        let reminders = TravelDelivery.reminders(plan: p, now: now, otherPendingCount: 0)
        XCTAssertLessThanOrEqual(reminders.count, 12)
        for r in reminders {
            XCTAssertTrue(r.id.hasPrefix(TravelDelivery.prefix))
            XCTAssertGreaterThan(r.fire, now)
            XCTAssertLessThan(r.fire, now.addingTimeInterval(48 * 3600))
            XCTAssertFalse(p.advice.filter { [.sleep, .rest].contains($0.kind) }.contains { $0.id != r.advice.id && $0.start <= r.fire && r.fire < $0.end })
            XCTAssertEqual(TravelDelivery.utcComponents(for: r.fire).date, r.fire)
        }
    }

    func testWidgetAndAppUseOneSnapshotAndExpiredAdviceIsNotShown() throws {
        let now = date("2026-12-23T07:00:00Z")
        let p = try AdaptiveSchedule.make(timeline: timeline(), settings: settings(), sleeps: records(now: now), now: now)
        let widget = TravelWidgetSnapshot(plan: p, destination: "Manila", destinationZone: "Asia/Manila")
        XCTAssertEqual(widget.plan.active(at: now), p.active(at: now))
        let boundaries = widget.boundaries(after: now)
        XCTAssertEqual(boundaries, Array(Set(boundaries)).sorted())
        XCTAssertTrue(widget.plan.active(at: p.validUntil).isEmpty)
        XCTAssertNil(widget.plan.next(at: p.validUntil))
        XCTAssertTrue(widget.boundaries(after: p.validUntil).isEmpty)
    }

    func testOfflineDocumentRoundTripAndCorruptionCannotReplaceSavedPlan() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let now = date("2026-12-23T07:00:00Z")
        var document = try TravelDocument(timeline: timeline(), settings: settings(), sleeps: records(now: now))
        try document.recalculate(now: now)
        let store = TravelDocumentStore(fileURL: url)
        try await store.save(document)
        let bytes = try Data(contentsOf: url)
        let reopened = try await TravelDocumentStore(fileURL: url).load()
        XCTAssertEqual(reopened?.plan, document.plan)
        XCTAssertEqual(try reopened?.timeline().itinerary, try document.timeline().itinerary)
        XCTAssertThrowsError(try TravelDocumentStore.decode(Data("{\"version\":99}".utf8)))
        XCTAssertThrowsError(try TravelDocumentStore.decode(Data("bad".utf8)))
        XCTAssertEqual(bytes, try Data(contentsOf: url))
        var bad = document; bad.settings.sleepHours = 2
        do { try await store.save(bad); XCTFail("Invalid replacement accepted") } catch { }
        XCTAssertEqual(bytes, try Data(contentsOf: url))
    }

    func testDocumentRetainsBoundedPriorRecommendationsAndFeedback() throws {
        let now = date("2026-12-23T07:00:00Z")
        var d = try TravelDocument(timeline: timeline(), settings: settings(), sleeps: records(now: now))
        try d.recalculate(now: now)
        let old = try XCTUnwrap(d.plan)
        d.sleeps += records(now: now.addingTimeInterval(86400), count: 1)
        try d.recalculate(now: now.addingTimeInterval(86400))
        XCTAssertFalse(d.history.isEmpty)
        XCTAssertTrue(d.history.allSatisfy { old.advice.contains($0) })
        XCTAssertLessThanOrEqual(d.history.count, 200)
    }

    func testInvalidPreferencesAndObservationsFailBeforeAdviceIsProduced() throws {
        let now = date("2026-12-23T07:00:00Z")
        var s = settings(); s.wakeMinutes = 1440
        XCTAssertThrowsError(try AdaptiveSchedule.make(timeline: timeline(), settings: s, sleeps: [], now: now))
        s = settings(); s.sleepHours = .nan
        XCTAssertThrowsError(try s.validate())
        s = settings(); s.homeZone = "Invalid/Zone"
        XCTAssertThrowsError(try s.validate())
        XCTAssertThrowsError(try TravelSleep(start: now, end: now.addingTimeInterval(-1)).validate())
        XCTAssertThrowsError(try TravelSleep(start: now, end: now.addingTimeInterval(90000)).validate())
    }

    func testOriginalVersionOneItineraryImportsWithoutInventingAgeOrReminderPermission() throws {
        let original = try timeline()
        let bytes = try ItineraryStore.encode(original)
        let imported = try TravelDocumentStore.decodeImport(bytes)
        XCTAssertEqual(try imported.timeline().itinerary, original.itinerary)
        XCTAssertEqual(imported.settings.ageGroup, .unknown)
        XCTAssertFalse(imported.settings.notifications)
        XCTAssertTrue(imported.sleeps.isEmpty)
        XCTAssertThrowsError(try TravelDocumentStore.decode(bytes), "Normal travel loading must remain strict")
        XCTAssertThrowsError(try TravelDocumentStore.decodeImport(Data("{\"version\":1,\"itineraryData\":\"broken\",\"flights\":[],\"rests\":[]}".utf8)))
    }

    func testManualSleepCorrectionTakesPriorityOverALongerDetectedBlock() throws {
        let now = date("2026-12-23T07:00:00Z")
        let detected = TravelSleep(start: now.addingTimeInterval(-8 * 3600), end: now, zoneIdentifier: "Europe/London")
        let corrected = TravelSleep(start: now.addingTimeInterval(-6 * 3600), end: now, zoneIdentifier: "Europe/London", manual: true)
        for samples in [[detected, corrected], [corrected, detected]] {
            let p = try AdaptiveSchedule.make(timeline: timeline(), settings: settings(), sleeps: samples, now: now)
            XCTAssertEqual(p.recordedNights, 1)
            XCTAssertEqual(p.days.first?.sleepHours, 8.5, "The corrected short night must inform sleep opportunity")
        }
    }
}

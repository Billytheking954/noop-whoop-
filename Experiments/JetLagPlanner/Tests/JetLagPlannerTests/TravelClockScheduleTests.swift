import Foundation
import XCTest
@testable import JetLagPlanner

final class TravelClockScheduleTests: XCTestCase {
    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    private func timeline(from origin: String, to destination: String, departure: Date) throws -> JourneyTimeline {
        let from = try Place(id: origin, name: origin, zoneIdentifier: origin)
        let to = try Place(id: destination, name: destination, zoneIdentifier: destination)
        let flight = try Flight(departure: .init(instant: departure, place: from),
                                arrival: .init(instant: departure.addingTimeInterval(14 * 3600), place: to))
        return try JourneyTimeline(itinerary: Itinerary(flights: [flight]))
    }

    func testWidgetContextAndLegacySnapshotCompatibility() throws {
        let now = date("2026-12-23T07:00:00Z")
        let journey = try timeline(from: "Europe/London", to: "Asia/Manila", departure: now.addingTimeInterval(3600))
        let original = try AdaptiveSchedule.make(timeline: journey, settings: TravelSettings(), sleeps: [], now: now)
        let flight = journey.itinerary.flights[0]
        let active = TravelAdvice(kind: .sleep, start: flight.departure.instant,
            end: flight.departure.instant.addingTimeInterval(3600), zoneIdentifier: "Europe/London", flightOpportunity: true)
        let next = TravelAdvice(kind: .rest, start: active.end, end: active.end.addingTimeInterval(3600), zoneIdentifier: "Europe/London")
        let spanning = TravelAdvice(kind: .rest, start: flight.departure.instant.addingTimeInterval(-60),
            end: active.end, zoneIdentifier: "Europe/London")
        let plan = TravelPlan(version: original.version, inputKey: original.inputKey, configurationKey: original.configurationKey,
            generatedAt: now, validUntil: original.validUntil, lastSleepEnd: nil, recordedNights: 0,
            timedLightAvailable: false, notes: [], days: original.days, advice: [active, next], acknowledgedAdviceIDs: [])
        let snapshot = TravelWidgetSnapshot(plan: plan, destination: "Manila", destinationZone: "Asia/Manila", timeline: journey)
        XCTAssertEqual(snapshot.adviceContexts?[active.id], "Europe/London → Asia/Manila")
        XCTAssertNil(TravelWidgetSnapshot.context(for: spanning, in: journey))
        XCTAssertEqual(snapshot.primaryAdvice(at: now), active)
        XCTAssertEqual(snapshot.followingAdvice(at: now), next)
        XCTAssertEqual(snapshot.primaryAdvice(at: active.start), active)
        XCTAssertEqual(snapshot.primaryAdvice(at: active.end), next)
        XCTAssertNil(snapshot.primaryAdvice(at: plan.validUntil))
        XCTAssertEqual(try JSONDecoder().decode(TravelWidgetSnapshot.self, from: JSONEncoder().encode(snapshot)), snapshot)
        let legacy = TravelWidgetSnapshot(plan: plan, destination: "Manila", destinationZone: "Asia/Manila")
        let decoded = try JSONDecoder().decode(TravelWidgetSnapshot.self, from: JSONEncoder().encode(legacy))
        XCTAssertNil(decoded.adviceContexts)
        XCTAssertEqual(decoded.primaryAdvice(at: now), active)
    }

    func testSchedulesAcrossAustralianFoldsGapsAndFractionalZonesKeepAbsoluteOrder() throws {
        let zones = ["Australia/Sydney", "Australia/Adelaide", "Australia/Darwin", "Australia/Lord_Howe", "Asia/Manila", "Asia/Kathmandu", "Pacific/Chatham"]
        for stamp in ["2027-04-01T07:00:00Z", "2027-09-30T07:00:00Z", "2027-03-26T07:00:00Z", "2027-10-29T07:00:00Z"] {
            for zone in zones {
                let now = date(stamp)
                let t = try timeline(from: "Europe/London", to: zone, departure: now.addingTimeInterval(86400))
                let sleep = (0..<7).map { n -> TravelSleep in
                    let end = now.addingTimeInterval(-Double(n) * 86400)
                    return TravelSleep(start: end.addingTimeInterval(-8 * 3600), end: end, zoneIdentifier: "Europe/London")
                }
                let p = try AdaptiveSchedule.make(timeline: t, settings: TravelSettings(ageGroup: .adult), sleeps: sleep, now: now)
                try p.validate()
                for pair in zip(p.days, p.days.dropFirst()) {
                    let elapsed = pair.1.wake.timeIntervalSince(pair.0.wake)
                    XCTAssertTrue((23 * 3600...25 * 3600).contains(elapsed), "\(zone) \(stamp)")
                }
                for advice in p.advice where advice.kind == .sleep && advice.end.timeIntervalSince(advice.start) >= 7 * 3600 {
                    XCTAssertLessThanOrEqual(advice.end.timeIntervalSince(advice.start), 8 * 3600 + 1)
                }
                XCTAssertTrue(p.days.dropFirst(6).allSatisfy { $0.zoneIdentifier == zone })
            }
        }
    }

    func testDateLineJourneysBothDirectionsUseInstantsAndNormalizedShift() throws {
        let now = date("2026-12-23T07:00:00Z")
        for (from, to) in [("Australia/Sydney", "America/Los_Angeles"), ("America/Los_Angeles", "Australia/Sydney"), ("Pacific/Auckland", "Pacific/Honolulu")] {
            let t = try timeline(from: from, to: to, departure: now.addingTimeInterval(86400))
            let p = try AdaptiveSchedule.make(timeline: t, settings: TravelSettings(homeZone: from, ageGroup: .adult), sleeps: [], now: now)
            try p.validate()
            XCTAssertEqual(t.itinerary.flights[0].elapsed, 14 * 3600)
            let a = t.itinerary.flights[0].arrival
            XCTAssertEqual(a.shown(at: t.itinerary.flights[0].departure.place).instant, a.instant)
            XCTAssertTrue(p.days.allSatisfy { abs($0.shiftMinutes) <= 60 })
        }
    }

    func testHostTimezoneDoesNotMoveTicketAdviceOrUTCNotificationTriggers() throws {
        let old = NSTimeZone.default; defer { NSTimeZone.default = old }
        let now = date("2026-12-23T07:00:00Z")
        let t = try timeline(from: "Europe/London", to: "Australia/Adelaide", departure: now.addingTimeInterval(86400))
        let settings = TravelSettings(ageGroup: .adult)
        var original: TravelPlan?
        for zone in ["Europe/London", "Australia/Sydney", "Australia/Adelaide", "Australia/Darwin", "Asia/Manila", "Pacific/Honolulu"] {
            NSTimeZone.default = TimeZone(identifier: zone)!
            let p = try AdaptiveSchedule.make(timeline: t, settings: settings, sleeps: [], now: now)
            if let original { XCTAssertEqual(p, original) } else { original = p }
            for r in TravelDelivery.reminders(plan: p, now: now, otherPendingCount: 0) {
                XCTAssertEqual(TravelDelivery.utcComponents(for: r.fire).date, r.fire)
            }
        }
    }

    func testThreeCloseFlightSleepsCannotMasqueradeAsThreeIndependentNights() throws {
        let now = date("2026-12-23T07:00:00Z")
        let t = try timeline(from: "Europe/London", to: "Europe/Paris", departure: now.addingTimeInterval(86400))
        let samples = (0..<3).map { n -> TravelSleep in
            let end = now.addingTimeInterval(-Double(n) * 8 * 3600)
            return TravelSleep(start: end.addingTimeInterval(-4 * 3600), end: end, zoneIdentifier: "Europe/London")
        }
        let p = try AdaptiveSchedule.make(timeline: t, settings: TravelSettings(ageGroup: .adult, cautiousMode: false), sleeps: samples, now: now)
        XCTAssertLessThan(p.recordedNights, 3)
        XCTAssertFalse(p.timedLightAvailable)
    }

    func testCompletedOrSkippedFutureAdviceIsNotRescheduled() throws {
        let now = date("2026-12-23T07:00:00Z")
        let t = try timeline(from: "Europe/London", to: "Europe/Paris", departure: now.addingTimeInterval(86400))
        let s = TravelSettings(ageGroup: .adult)
        let p = try AdaptiveSchedule.make(timeline: t, settings: s, sleeps: [], now: now)
        let reminders = TravelDelivery.reminders(plan: p, now: now, otherPendingCount: 0)
        let first = try XCTUnwrap(reminders.first)
        for outcome in [TravelFeedback.Outcome.completed, .skipped] {
            let updated = try AdaptiveSchedule.make(timeline: t, settings: s, sleeps: [], now: now, previous: p,
                                                    feedback: [TravelFeedback(advice: first.advice, outcome: outcome, at: now)])
            XCTAssertFalse(TravelDelivery.reminders(plan: updated, now: now, otherPendingCount: 0).contains { $0.id == first.id })
        }
    }

    func testPediatricModeDoesNotProduceAnAutomaticSleepOrCaffeineSchedule() throws {
        let now = date("2026-12-23T07:00:00Z")
        let t = try timeline(from: "Europe/London", to: "Asia/Manila", departure: now.addingTimeInterval(86400))
        let p = try AdaptiveSchedule.make(timeline: t, settings: TravelSettings(sleepHours: 10, ageGroup: .child), sleeps: [], now: now)
        XCTAssertTrue(p.advice.isEmpty)
        XCTAssertTrue(TravelDelivery.reminders(plan: p, now: now, otherPendingCount: 0).isEmpty)
    }

    func testPermissionAndCaffeineChangesDoNotAdvanceSleepSchedule() throws {
        let now = date("2026-12-23T07:00:00Z")
        let t = try timeline(from: "Europe/London", to: "Europe/Paris", departure: now.addingTimeInterval(86400))
        var s = TravelSettings(ageGroup: .adult, cautiousMode: false)
        let p = try AdaptiveSchedule.make(timeline: t, settings: s, sleeps: [], now: now)
        s.notifications = true
        let permission = try AdaptiveSchedule.make(timeline: t, settings: s, sleeps: [], now: now, previous: p)
        XCTAssertEqual(permission, p)
        s.usesCaffeine = true
        let caffeine = try AdaptiveSchedule.make(timeline: t, settings: s, sleeps: [], now: now, previous: p)
        XCTAssertEqual(caffeine.days, p.days)
        XCTAssertNotEqual(caffeine.inputKey, p.inputKey)
    }

    func testForecastExpiryCannotLeaveAnActionOrWidgetBoundaryBeyondItsValidity() throws {
        let now = date("2026-12-23T07:00:00Z")
        let t = try timeline(from: "Europe/London", to: "Europe/Paris", departure: date("2026-12-24T18:00:00Z"))
        let p = try AdaptiveSchedule.make(timeline: t,
            settings: TravelSettings(ageGroup: .adult, usesCaffeine: true, cautiousMode: false), sleeps: [], now: now)
        XCTAssertTrue(p.advice.allSatisfy { $0.end <= p.validUntil })
        let widget = TravelWidgetSnapshot(plan: p, destination: "Paris", destinationZone: "Europe/Paris")
        XCTAssertTrue(widget.boundaries(after: p.validUntil).isEmpty)
    }
    func testNewSleepAndOfflineReopenCannotRewriteStartedWakeTargets() async throws {
        let now = date("2026-12-23T07:00:00Z")
        let t = try timeline(from: "Europe/London", to: "Australia/Sydney", departure: now.addingTimeInterval(86400))
        var d = try TravelDocument(timeline: t, settings: TravelSettings(ageGroup: .adult, cautiousMode: false))
        try d.recalculate(now: now)
        let original = try XCTUnwrap(d.plan)
        let current = try XCTUnwrap(original.days.first { $0.wake > now })
        let opening = current.wake.addingTimeInterval(-3600)
        // A corrected earlier night becomes available while the next opportunity is already underway.
        let end = now.addingTimeInterval(-3600)
        d.sleeps = [TravelSleep(start: end.addingTimeInterval(-6 * 3600), end: end, zoneIdentifier: "Europe/London", manual: true)]
        try d.recalculate(now: opening)
        XCTAssertTrue(try XCTUnwrap(d.plan).days.contains(current), "Ongoing wake target moved retrospectively")
        for old in original.days where old.wake >= opening.addingTimeInterval(-86400 - 3600) && old.wake.addingTimeInterval(-old.sleepHours * 3600) <= opening {
            XCTAssertTrue(try XCTUnwrap(d.plan).days.contains(old))
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try await TravelDocumentStore(fileURL: file).save(d)
        let loaded = try await TravelDocumentStore(fileURL: file).load()
        var reopened = try XCTUnwrap(loaded)
        try reopened.recalculate(now: opening.addingTimeInterval(60))
        XCTAssertTrue(try XCTUnwrap(reopened.plan).days.contains(current))
        // A deliberate preference edit is a new schedule, not silent recomputation of the old one.
        reopened.settings.wakeMinutes += 120
        try reopened.recalculate(now: opening)
        XCTAssertNotEqual(reopened.plan?.configurationKey, original.configurationKey)
    }

    func testFractionalAdviceUsesExactlyTheSystemTriggerInstantWhenRetained() throws {
        let now = date("2026-12-23T07:00:00Z")
        let t = try timeline(from: "Europe/London", to: "Europe/Paris", departure: now.addingTimeInterval(86400))
        let original = try AdaptiveSchedule.make(timeline: t, settings: TravelSettings(ageGroup: .adult), sleeps: [], now: now)
        let advice = TravelAdvice(kind: .avoidLight, start: now.addingTimeInterval(90.75),
                                  end: now.addingTimeInterval(1800.75), zoneIdentifier: "Europe/London")
        let p = TravelPlan(version: original.version, inputKey: original.inputKey, configurationKey: original.configurationKey,
            generatedAt: now, validUntil: original.validUntil, lastSleepEnd: nil, recordedNights: 0,
            timedLightAvailable: false, notes: [], days: original.days, advice: [advice], acknowledgedAdviceIDs: [])
        let r = try XCTUnwrap(TravelDelivery.reminders(plan: p, now: now, otherPendingCount: 0).first)
        XCTAssertEqual(r.fire, now.addingTimeInterval(90))
        XCTAssertEqual(r.fire, advice.start)
        let snapshot = TravelWidgetSnapshot(plan: p, destination: "Paris", destinationZone: "Europe/Paris")
        XCTAssertEqual(snapshot.boundaries(after: now).first, r.fire)
        XCTAssertEqual(snapshot.primaryAdvice(at: r.fire)?.start, r.fire)
        let decoded = try JSONDecoder().decode(TravelPlan.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(decoded.advice, p.advice)
        // A legacy fractional timestamp normalizes on read while preserving its feedback ID.
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(advice)) as? [String: Any])
        legacy["start"] = advice.start.timeIntervalSinceReferenceDate + 0.75
        legacy["end"] = advice.end.timeIntervalSinceReferenceDate + 0.75
        let restored = try JSONDecoder().decode(TravelAdvice.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertEqual(restored, advice)
        XCTAssertEqual(TravelDelivery.utcComponents(for: r.fire).date, r.fire)
        let opening = now.addingTimeInterval(60)
        XCTAssertTrue(TravelDelivery.reminders(plan: p, now: opening, otherPendingCount: 0).isEmpty)
        XCTAssertEqual(TravelDelivery.reminders(plan: p, now: opening, otherPendingCount: 0,
                                               retaining: [r.id: r.fire]), [r])
        XCTAssertTrue(TravelDelivery.reminders(plan: p, now: r.fire, otherPendingCount: 0,
                                              retaining: [r.id: r.fire]).isEmpty)
    }

    func testEarlyRecordedWakeKeepsTheNextNonOverlappingSleepOpportunity() throws {
        let now = date("2026-12-23T07:00:00Z")
        let t = try timeline(from: "Europe/London", to: "Australia/Sydney", departure: now.addingTimeInterval(86400))
        let settings = TravelSettings(ageGroup: .adult, cautiousMode: false)
        let original = try AdaptiveSchedule.make(timeline: t, settings: settings, sleeps: [], now: now)
        let current = try XCTUnwrap(original.days.first { $0.wake > now })
        for minutes in [0.0, 30, 60, 90] {
            let opening = current.wake.addingTimeInterval(-current.sleepHours * 3600 + minutes * 60)
            let sleep = TravelSleep(start: opening.addingTimeInterval(-6 * 3600), end: opening,
                                    zoneIdentifier: "Europe/London", manual: true)
            let p = try AdaptiveSchedule.make(timeline: t, settings: settings, sleeps: [sleep],
                                              now: opening, previous: original)
            XCTAssertTrue(p.days.contains(current))
            let next = try XCTUnwrap(p.days.first { $0.wake > current.wake })
            XCTAssertLessThan(next.wake.timeIntervalSince(current.wake), 36 * 3600,
                              "Preserving a started target must not skip the next non-overlapping opportunity")
            XCTAssertGreaterThanOrEqual(next.wake.addingTimeInterval(-next.sleepHours * 3600), current.wake)
        }
    }

}

extension TravelClockScheduleTests {
    func testLargeEastboundOvernightArrivalProtectsCabinSleepAndLocalBreakfast() throws {
        // Synthetic 14-hour flight arriving at 07:00 local time.
        let journey = try timeline(from: "Europe/London", to: "Australia/Brisbane",
                                   departure: date("2027-02-04T07:00:00Z"))
        let now = date("2027-02-03T07:00:00Z")
        let settings = TravelSettings(ageGroup: .adult)
        let plan = try AdaptiveSchedule.make(timeline: journey, settings: settings, sleeps: [], now: now)
        let widget = TravelWidgetSnapshot(plan: plan, destination: "Brisbane", destinationZone: "Australia/Brisbane")
        XCTAssertEqual(widget.primaryAdvice(at: date("2027-02-04T15:00:00Z"))?.kind, .sleep)
        let morning = date("2027-02-04T22:30:00Z")
        XCTAssertTrue(plan.active(at: morning).contains { $0.kind == .breakfast })
        XCTAssertTrue(plan.active(at: morning).contains { $0.kind == .stayAwake })
        XCTAssertFalse(plan.timedLightAvailable)
        XCTAssertTrue(plan.days.allSatisfy { abs($0.shiftMinutes) <= 30 })
        let reopened = try AdaptiveSchedule.make(timeline: journey, settings: settings, sleeps: [],
                                                  now: morning, previous: plan)
        XCTAssertEqual(reopened.active(at: morning), plan.active(at: morning))
    }
}

extension TravelClockScheduleTests {
    func testExtendedStopAndMissedDestinationNight() throws {
        // Synthetic airports and dates. All ticket instants below are UTC.
        let ports = try ["Europe/Dublin", "Asia/Qatar", "Asia/Singapore", "Australia/Brisbane"].map {
            try Place(id: $0, name: $0, zoneIdentifier: $0)
        }
        let times = ["01T22", "02T02", "02T23", "03T09", "03T13", "03T21"].map {
            date("2027-02-" + $0 + ":00:00Z")
        }
        let legs = try (0..<3).map { i in
            try Flight(departure: .init(instant: times[2*i], place: ports[i]),
                       arrival: .init(instant: times[2*i+1], place: ports[i+1]))
        }
        let journey = try JourneyTimeline(itinerary: Itinerary(flights: legs))
        let settings = TravelSettings(homeZone: ports[0].zone.identifier, wakeMinutes: 390,
                                      sleepHours: 8.5, ageGroup: .teen)
        let now = date("2027-01-31T20:00:00Z")
        let plan = try AdaptiveSchedule.make(timeline: journey, settings: settings, sleeps: [], now: now)
        XCTAssertFalse(plan.timedLightAvailable)
        XCTAssertTrue(plan.advice.contains { $0.kind == .sleep && $0.end == date("2027-02-01T06:30:00Z") })
        let stop = plan.advice.filter { $0.kind == .sleep && $0.start >= times[1] && $0.end <= times[2] }
        XCTAssertEqual(stop.count, 2)
        let night = try XCTUnwrap(stop.last)
        XCTAssertEqual(night.end, date("2027-02-02T20:30:00Z"))
        let cabin = try XCTUnwrap(plan.advice.first { $0.kind == .sleep && $0.flightOpportunity })
        XCTAssertEqual(cabin.start, times[4].addingTimeInterval(3600))
        XCTAssertEqual(cabin.end, times[5].addingTimeInterval(-3600))
        func recovery(_ intervals: [(Double, Double)], skipped: Bool = false) throws -> TravelAdvice? {
            let records = intervals.map { a, b in
                TravelSleep(start: night.start.addingTimeInterval(a*3600), end: night.start.addingTimeInterval(b*3600))
            }
            let updated = try AdaptiveSchedule.make(timeline: journey, settings: settings, sleeps: records,
                now: night.end, previous: plan, feedback: skipped ? [.init(advice: night, outcome: .skipped, at: night.end)] : [])
            let widget = TravelWidgetSnapshot(plan: updated, destination: "BNE", destinationZone: ports[3].zone.identifier)
            let item = widget.primaryAdvice(at: times[2].addingTimeInterval(3600))
            XCTAssertEqual(widget.primaryAdvice(at: cabin.start), cabin)
            return item?.kind == .rest ? item : nil
        }
        let missed = try AdaptiveSchedule.make(timeline: journey, settings: settings, sleeps: [],
            now: cabin.end, previous: plan, feedback: [.init(advice: cabin, outcome: .skipped, at: cabin.end)])
        let nap = try XCTUnwrap(missed.advice.first { $0.kind == .rest && $0.start > times[5] })
        XCTAssertEqual(nap.end.timeIntervalSince(nap.start), 1200)
        XCTAssertEqual(missed.active(at: nap.start).map(\.kind), [.rest])
        let first = try XCTUnwrap(stop.first)
        let skippedFirst = TravelFeedback(advice: first, outcome: .skipped, at: first.end)
        for hours in [0, 4, 8] {
            let records = hours == 0 ? [] : [TravelSleep(start: night.start,
                end: night.start.addingTimeInterval(Double(hours) * 3600))]
            let result = try AdaptiveSchedule.make(timeline: journey, settings: settings, sleeps: records,
                now: night.end, previous: plan, feedback: [skippedFirst])
            let widget = TravelWidgetSnapshot(plan: result, destination: "BNE", destinationZone: ports[3].zone.identifier)
            XCTAssertEqual(widget.primaryAdvice(at: times[2].addingTimeInterval(3600))?.kind == .rest, hours == 4)
        }
        let short = TravelSleep(start: cabin.start, end: cabin.start.addingTimeInterval(7200))
        let early = try AdaptiveSchedule.make(timeline: journey, settings: settings,
            sleeps: [short], now: short.end, previous: plan)
        let partial = try AdaptiveSchedule.make(timeline: journey, settings: settings,
            sleeps: [short], now: cabin.end, previous: early)
        let caughtUp = try AdaptiveSchedule.make(timeline: journey, settings: settings,
            sleeps: [short, TravelSleep(start: short.end, end: cabin.end)], now: cabin.end, previous: partial)
        XCTAssertFalse(caughtUp.active(at: nap.start).contains { $0.kind == .rest })
        XCTAssertEqual(partial.active(at: nap.start).map(\.kind), [.rest])
        XCTAssertNil(try recovery([]))
        XCTAssertNotNil(try recovery([], skipped: true))
        XCTAssertNotNil(try recovery([(0, 2), (1, 3)]))
        XCTAssertNil(try recovery([(0, 2), (3, 5)]))
        let unknown = try AdaptiveSchedule.make(timeline: journey, settings: TravelSettings(), sleeps: [], now: now)
        XCTAssertTrue(unknown.advice.isEmpty)
    }
}

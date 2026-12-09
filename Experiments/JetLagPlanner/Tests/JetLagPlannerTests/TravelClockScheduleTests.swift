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
}

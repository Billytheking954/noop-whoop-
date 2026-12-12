import Foundation
import XCTest
@testable import JetLagPlanner

final class DayTimelineTests: XCTestCase {
    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    private func journey(_ from: String = "Europe/London", _ to: String = "Australia/Brisbane",
                         departure: String = "2026-12-12T10:00:00Z", arrival: String = "2026-12-13T04:00:00Z") throws -> JourneyTimeline {
        let origin = try Place(id: from, name: from, zoneIdentifier: from)
        let destination = try Place(id: to, name: to, zoneIdentifier: to)
        return try JourneyTimeline(itinerary: Itinerary(flights: [Flight(
            departure: .init(instant: date(departure), place: origin),
            arrival: .init(instant: date(arrival), place: destination))]))
    }

    func testExtremeImportedHistoryCannotExpandTheDaySelectorWithoutBound() throws {
        let now = date("2026-12-10T12:00:00Z")
        let ancient = TravelAdvice(kind: .rest, start: Date(timeIntervalSince1970: -1e15),
                                   end: Date(timeIntervalSince1970: -1e15 + 3600), zoneIdentifier: "Europe/London")
        var document = try TravelDocument(timeline: journey(), settings: TravelSettings())
        document.history = [ancient]
        // This is a valid existing-format import: rendering must remain bounded after decoding it.
        let imported = try TravelDocumentStore.decodeImport(TravelDocumentStore.encode(document))
        let model = TravelDayTimeline(timeline: try imported.timeline(), plan: imported.plan,
                                     history: imported.history, now: now)
        XCTAssertLessThanOrEqual(model.dates.count, 733)
        XCTAssertEqual(model.selectedDate(nil, now: now), date("2026-12-10T00:00:00Z"))
        XCTAssertEqual(model.advice, [ancient], "Presentation bounds must preserve recorded history")
    }

    func testDefaultsToTodayAndIncludesWholeItineraryEvenWithoutAdvice() throws {
        let now = date("2026-12-10T12:00:00Z")
        let model = TravelDayTimeline(timeline: try journey(), plan: nil, now: now)
        XCTAssertEqual(model.selectedDate(nil, now: now), date("2026-12-10T00:00:00Z"))
        XCTAssertEqual(model.dates.last, date("2026-12-13T00:00:00Z"))
        for day in model.dates { XCTAssertEqual(model.selectedDate(day, now: now), day) }
        XCTAssertEqual(model.selectedDate(.distantPast, now: now), model.dates.first)
        XCTAssertEqual(model.selectedDate(.distantFuture, now: now), model.dates.last)
    }

    func testOvernightCarryoverAndMidnightExclusiveBoundaryDeduplicateHistory() throws {
        let a = TravelAdvice(kind: .sleep, start: date("2026-12-10T23:00:00Z"), end: date("2026-12-11T07:00:00Z"), zoneIdentifier: "Australia/Brisbane")
        let midnight = TravelAdvice(kind: .rest, start: date("2026-12-10T22:00:00Z"), end: date("2026-12-11T00:00:00Z"), zoneIdentifier: "Europe/London")
        let model = TravelDayTimeline(timeline: try journey(), plan: nil, history: [a, a, midnight], now: date("2026-12-10T12:00:00Z"))
        XCTAssertEqual(model.recommendations(on: date("2026-12-10T00:00:00Z")).map(\.id), [midnight.id])
        XCTAssertEqual(model.recommendations(on: date("2026-12-11T00:00:00Z")), [a])
        XCTAssertTrue(model.recommendations(on: date("2026-12-12T00:00:00Z")).isEmpty)
        let label = TravelTimelineClock.range(a, timeline: try journey(), browsingDay: date("2026-12-11T00:00:00Z"), calendar: model.calendar)
        XCTAssertEqual(label, "11 Dec 09:00–17:00 · Brisbane")
    }

    func testFlightUsesDestinationClockAndPreArrivalGroundUsesOrigin() throws {
        let t = try journey()
        let before = date("2026-12-11T12:00:00Z"), flight = date("2026-12-12T12:00:00Z")
        XCTAssertEqual(TravelTimelineClock.zone(at: before, in: t).zone.identifier, "Europe/London")
        XCTAssertEqual(TravelTimelineClock.zone(at: flight, in: t).zone.identifier, "Australia/Brisbane")
        XCTAssertTrue(TravelTimelineClock.zone(at: flight, in: t).inFlight)
        XCTAssertFalse(TravelTimelineClock.zone(at: t.itinerary.flights[0].arrival.instant, in: t).inFlight)
        let cross = TravelAdvice(kind: .avoidCaffeine, start: before, end: flight, zoneIdentifier: "Australia/Brisbane")
        let model = TravelDayTimeline(timeline: t, plan: nil, now: before)
        let label = TravelTimelineClock.range(cross, timeline: t, browsingDay: model.dates[0], calendar: model.calendar)
        XCTAssertEqual(label, TravelTimelineClock.range(cross))
        XCTAssertTrue(label.contains("12 Dec 22:00 · Brisbane"))
    }

    func testDSTAndDateLineSelectionUseCalendarDaysNot86400Seconds() throws {
        let now = date("2027-03-27T12:00:00Z")
        let t = try journey(departure: "2027-03-29T10:00:00Z", arrival: "2027-03-30T04:00:00Z")
        let model = TravelDayTimeline(timeline: t, plan: nil, now: now)
        XCTAssertTrue(zip(model.dates, model.dates.dropFirst()).contains { $1.timeIntervalSince($0) == 23 * 3600 })
        let line = try journey("Pacific/Auckland", "Pacific/Honolulu")
        let local = TravelDayTimeline(timeline: line, plan: nil, now: date("2026-12-10T12:00:00Z"))
        XCTAssertEqual(local.selectedDate(nil, now: date("2026-12-10T12:00:00Z")), date("2026-12-10T11:00:00Z"))
        let fold = try journey(departure: "2027-10-30T10:00:00Z", arrival: "2027-11-01T04:00:00Z")
        let folded = TravelDayTimeline(timeline: fold, plan: nil, now: date("2027-10-29T12:00:00Z"))
        XCTAssertTrue(zip(folded.dates, folded.dates.dropFirst()).contains { $1.timeIntervalSince($0) == 25 * 3600 })
    }

    func testMidnightFollowsTodayUntilAnExplicitSelection() throws {
        let t = try journey()
        let now = date("2026-12-10T23:59:00Z")
        let model = TravelDayTimeline(timeline: t, plan: nil, now: now)
        let chosen = model.selectedDate(nil, now: now)
        let tomorrow = now.addingTimeInterval(120)
        XCTAssertEqual(model.selectedDate(nil, now: tomorrow), date("2026-12-11T00:00:00Z"))
        XCTAssertEqual(model.selectedDate(chosen, now: tomorrow), chosen)
    }

    func testRepeatedClockHourIsDisambiguatedWithoutRoutineOffsetClutter() throws {
        let t = try journey(departure: "2027-11-02T10:00:00Z", arrival: "2027-11-03T04:00:00Z")
        let a = TravelAdvice(kind: .rest, start: date("2027-10-31T00:15:00Z"), end: date("2027-10-31T01:45:00Z"), zoneIdentifier: "Europe/London")
        let model = TravelDayTimeline(timeline: t, plan: nil, history: [a], now: a.start)
        let label = TravelTimelineClock.range(a, timeline: t, browsingDay: model.selectedDate(nil, now: a.start), calendar: model.calendar)
        XCTAssertTrue(label.contains("01:15 "))
        XCTAssertTrue(label.contains("01:45 "))
        XCTAssertTrue(label.hasSuffix(" · London"))
        XCTAssertNotEqual(label, "31 Oct 01:15–01:45 · London")
        XCTAssertEqual(TravelTimelineClock.zoneLabel(TimeZone(identifier: "Australia/Adelaide")!, at: date("2026-12-10T12:00:00Z")), "Adelaide")
    }

    func testLocalDateFilteringDoesNotChangeWhenTravellerMovesZones() throws {
        let t = try journey()
        let sleep = TravelAdvice(kind: .sleep, start: date("2026-12-12T13:00:00Z"),
            end: date("2026-12-12T21:00:00Z"), zoneIdentifier: "Australia/Brisbane")
        for now in [date("2026-12-11T12:00:00Z"), date("2026-12-12T14:00:00Z"), date("2026-12-13T05:00:00Z")] {
            let model = TravelDayTimeline(timeline: t, plan: nil, history: [sleep], now: now)
            let dec12 = model.calendar.date(from: DateComponents(year: 2026, month: 12, day: 12))!
            let dec13 = model.calendar.date(byAdding: .day, value: 1, to: dec12)!
            XCTAssertEqual(model.recommendations(on: dec12), [sleep])
            XCTAssertEqual(model.recommendations(on: dec13), [sleep])
            XCTAssertFalse(model.continuesFromPreviousDay(sleep, on: dec12))
            XCTAssertTrue(model.continuesFromPreviousDay(sleep, on: dec13))
        }
        XCTAssertEqual(TravelTimelineClock.range(sleep), "12 Dec 23:00–13 Dec 07:00 · Brisbane")
    }

    func testDestinationMidnightIsExclusiveEvenWhileBrowsingFromOrigin() throws {
        let t = try journey()
        let item = TravelAdvice(kind: .stayAwake, start: date("2026-12-12T12:00:00Z"),
            end: date("2026-12-12T14:00:00Z"), zoneIdentifier: "Australia/Brisbane")
        let model = TravelDayTimeline(timeline: t, plan: nil, history: [item], now: date("2026-12-11T12:00:00Z"))
        XCTAssertEqual(model.recommendations(on: date("2026-12-12T00:00:00Z")), [item])
        XCTAssertTrue(model.recommendations(on: date("2026-12-13T00:00:00Z")).isEmpty)
    }

    func testTodayAtDepartureConnectionArrivalAndDateLine() throws {
        let t = try journey("Pacific/Auckland", "Pacific/Honolulu")
        for now in [date("2026-12-12T09:59:59Z"), date("2026-12-12T10:00:00Z"),
                    date("2026-12-13T03:59:59Z"), date("2026-12-13T04:00:00Z")] {
            let model = TravelDayTimeline(timeline: t, plan: nil, now: now)
            var expected = Calendar(identifier: .gregorian)
            expected.timeZone = now < t.itinerary.flights[0].departure.instant ? TimeZone(identifier: "Pacific/Auckland")! : TimeZone(identifier: "Pacific/Honolulu")!
            XCTAssertEqual(model.selectedDate(nil, now: now), expected.startOfDay(for: now))
        }
    }

    func testCaffeineHistoryIsHiddenRegardlessOfLegacyPreference() throws {
        let item = TravelAdvice(kind: .avoidCaffeine, start: date("2026-12-10T12:00:00Z"),
            end: date("2026-12-10T14:00:00Z"), zoneIdentifier: "Europe/London")
        for legacySetting in [false, true] {
            let model = TravelDayTimeline(timeline: try journey(), plan: nil, history: [item], now: item.start, usesCaffeine: legacySetting)
            XCTAssertTrue(model.advice.isEmpty)
        }
    }

    func testSimultaneousActionsUseSamePriorityAsDeliveryWithoutLosingChronology() throws {
        let now = date("2026-12-10T12:00:00Z")
        let zone = "Europe/London"
        let hydration = TravelAdvice(kind: .hydration, start: now, end: now.addingTimeInterval(3600), zoneIdentifier: zone)
        let awake = TravelAdvice(kind: .stayAwake, start: now, end: now.addingTimeInterval(3600), zoneIdentifier: zone)
        let later = TravelAdvice(kind: .breakfast, start: now.addingTimeInterval(60), end: now.addingTimeInterval(1800), zoneIdentifier: zone)
        for history in [[hydration, later, awake], [awake, hydration, later]] {
            let model = TravelDayTimeline(timeline: try journey(), plan: nil, history: history, now: now)
            XCTAssertEqual(model.recommendations(on: model.selectedDate(nil, now: now)), [awake, hydration, later])
        }
    }

    func testStateBoundariesDoNotTreatElapsedOrSkippedAsCompleted() {
        let start = date("2026-12-10T23:00:00Z"), end = date("2026-12-11T07:00:00Z")
        let a = TravelAdvice(kind: .sleep, start: start, end: end, zoneIdentifier: "Europe/London")
        func state(_ now: Date, until: Date = .distantFuture, feedback: [TravelFeedback] = []) -> TravelRecommendationState {
            .resolve(a, at: now, validUntil: until, feedback: feedback)
        }
        XCTAssertEqual(state(start.addingTimeInterval(-1)), .upcoming)
        XCTAssertEqual(state(start), .current)
        XCTAssertEqual(state(end.addingTimeInterval(-1)), .current)
        XCTAssertEqual(state(end), .elapsed)
        XCTAssertEqual(TravelRecommendationState.resolve(a, at: start, validUntil: .distantFuture, feedback: [], historical: true), .previous)
        XCTAssertEqual(state(start, until: start), .expired)
        XCTAssertEqual(state(start, feedback: [.init(advice: a, outcome: .completed, at: start)]), .completed)
        XCTAssertEqual(state(end, feedback: [.init(advice: a, outcome: .skipped, at: start)]), .skipped)
    }

    func testRepeatedBrisbaneWindowReproducesConservativeTeenPolicyWithoutChangingInstants() throws {
        let now = date("2026-12-10T10:00:00Z"), end = date("2026-12-10T04:16:00Z")
        let t = try journey()
        let sleeps = [TravelSleep(start: end.addingTimeInterval(-6 * 3600), end: end, zoneIdentifier: "Europe/London")]
        let p = try AdaptiveSchedule.make(timeline: t, settings: TravelSettings(ageGroup: .teen), sleeps: sleeps, now: now)
        let before = p.advice.filter { $0.kind == .sleep && $0.end < t.itinerary.flights[0].departure.instant }
        XCTAssertGreaterThanOrEqual(before.count, 2)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "Australia/Brisbane"); f.dateFormat = "HH:mm"
        for a in before {
            XCTAssertEqual(f.string(from: a.start), "05:46")
            XCTAssertEqual(f.string(from: a.end), "14:16")
            XCTAssertEqual(a.end.timeIntervalSince(a.start), 8.5 * 3600)
            XCTAssertEqual(TravelTimelineClock.zone(at: a.start, in: t).zone.identifier, "Europe/London")
        }
        XCTAssertTrue(p.days.allSatisfy { $0.shiftMinutes == 0 })
        XCTAssertFalse(p.timedLightAvailable)
        let adult = try AdaptiveSchedule.make(timeline: t, settings: TravelSettings(ageGroup: .adult), sleeps: sleeps, now: now)
        XCTAssertTrue(adult.days.contains { $0.shiftMinutes != 0 })
    }
}

import Foundation
import XCTest
@testable import JetLagPlanner

final class PlannerTests: XCTestCase {
    private func place(_ id: String, _ zone: String) throws -> Place {
        try Place(id: id, name: id, zoneIdentifier: zone)
    }

    private func at(_ place: Place, _ year: Int, _ month: Int, _ day: Int,
                    _ hour: Int, _ minute: Int = 0) throws -> DatedLocalTime {
        let clock = LocalClock(year: year, month: month, day: day, hour: hour, minute: minute)
        return DatedLocalTime(instant: try clock.instant(at: place), place: place)
    }

    func testOvernightConnectionKeepsLocalDatesAndActualDuration() throws {
        let rome = try place("FCO", "Europe/Rome")
        let dubai = try place("DXB", "Asia/Dubai")
        let delhi = try place("DEL", "Asia/Kolkata")
        let first = try Flight(departure: at(rome, 2028, 1, 12, 16),
                               arrival: at(dubai, 2028, 1, 13, 1))
        let last = try Flight(departure: at(dubai, 2028, 1, 14, 3),
                              arrival: at(delhi, 2028, 1, 14, 8, 30))
        let plan = try Itinerary(flights: [first, last])
        let connection = try XCTUnwrap(plan.connections.first)
        XCTAssertEqual(first.elapsed, 6 * 3600)
        XCTAssertEqual(last.elapsed, 4 * 3600)
        XCTAssertEqual(connection.elapsed, 26 * 3600)
        XCTAssertEqual(plan.elapsed, 36 * 3600)
        XCTAssertEqual(plan.arrivalClockDifferenceSeconds, 4 * 3600 + 30 * 60)
        let rest = try RestWindow(starts: at(dubai, 2028, 1, 13, 21),
                                  ends: at(dubai, 2028, 1, 14, 1))
        XCTAssertTrue(rest.fits(in: connection))
        XCTAssertEqual(rest.elapsed, 4 * 3600)
        XCTAssertEqual(rest.ends.shown(at: delhi).clock.minute, 30)
        XCTAssertEqual(rest.ends.shown(at: delhi).instant, rest.ends.instant)
        let tooLate = try RestWindow(starts: rest.starts, ends: at(dubai, 2028, 1, 14, 4))
        XCTAssertFalse(tooLate.fits(in: connection))
    }

    func testDateLineCanMakeArrivalDateLookEarlier() throws {
        let tokyo = try place("HND", "Asia/Tokyo")
        let honolulu = try place("HNL", "Pacific/Honolulu")
        let flight = try Flight(departure: at(tokyo, 2028, 6, 12, 2),
                                arrival: at(honolulu, 2028, 6, 11, 15))
        XCTAssertEqual(flight.elapsed, 8 * 3600)
        XCTAssertEqual(flight.departure.clock.day, 12)
        XCTAssertEqual(flight.arrival.clock.day, 11)
        XCTAssertEqual(try Itinerary(flights: [flight]).arrivalClockDifferenceSeconds, -19 * 3600)
    }

    func testNonexistentDSTTimeIsRejected() throws {
        let ny = try place("JFK", "America/New_York")
        let clock = LocalClock(year: 2027, month: 3, day: 14, hour: 2, minute: 30)
        XCTAssertThrowsError(try clock.instant(at: ny)) { XCTAssertEqual($0 as? PlannerError, .nonexistentLocalTime) }
    }

    func testRepeatedDSTTimeRequiresExplicitChoice() throws {
        let ny = try place("JFK", "America/New_York")
        let clock = LocalClock(year: 2027, month: 11, day: 7, hour: 1, minute: 30)
        XCTAssertThrowsError(try clock.instant(at: ny)) { XCTAssertEqual($0 as? PlannerError, .ambiguousLocalTime) }
        let early = try clock.instant(at: ny, repeatedTime: .earlier)
        let late = try clock.instant(at: ny, repeatedTime: .later)
        XCTAssertEqual(late.timeIntervalSince(early), 3600)
        XCTAssertEqual(DatedLocalTime(instant: early, place: ny).clock, clock)
        XCTAssertEqual(DatedLocalTime(instant: late, place: ny).clock, clock)
    }

    func testThirtyMinuteDSTFoldIsNotAssumedToBeOneHour() throws {
        let island = try place("LDH", "Australia/Lord_Howe")
        let clock = LocalClock(year: 2027, month: 4, day: 4, hour: 1, minute: 45)
        XCTAssertThrowsError(try clock.instant(at: island)) { XCTAssertEqual($0 as? PlannerError, .ambiguousLocalTime) }
        let early = try clock.instant(at: island, repeatedTime: .earlier)
        let late = try clock.instant(at: island, repeatedTime: .later)
        XCTAssertEqual(late.timeIntervalSince(early), 1_800)
    }

    func testSwappingDisplayZonePreservesInstantAndFullLocalDate() throws {
        let ny = try place("JFK", "America/New_York")
        let berlin = try place("BER", "Europe/Berlin")
        let instant = try at(ny, 2028, 12, 31, 20, 45)
        let shown = instant.shown(at: berlin)
        XCTAssertEqual(shown.clock, LocalClock(year: 2029, month: 1, day: 1, hour: 2, minute: 45))
        XCTAssertEqual(shown.instant, instant.instant)
        XCTAssertEqual(shown.shown(at: ny), instant)
    }

    func testDateLineRuleCanSkipAnEntireLocalDate() throws {
        let apia = try place("APW", "Pacific/Apia")
        XCTAssertThrowsError(try at(apia, 2011, 12, 30, 14)) {
            XCTAssertEqual($0 as? PlannerError, .nonexistentLocalTime)
        }
    }

    func testQuarterHourTimeZoneAndArrivalOffset() throws {
        let kathmandu = try place("KTM", "Asia/Kathmandu")
        let london = try place("LON", "Europe/London")
        let flight = try Flight(departure: at(london, 2028, 3, 25, 22),
                                arrival: at(kathmandu, 2028, 3, 26, 14))
        XCTAssertEqual(try Itinerary(flights: [flight]).arrivalClockDifferenceSeconds, 4 * 3600 + 45 * 60)
        XCTAssertEqual(flight.arrival.shown(at: london).clock.hour, 9)
        XCTAssertEqual(flight.arrival.shown(at: london).clock.minute, 15)
    }

    func testNowAndNextAtAnOvernightConnection() throws {
        let paris = try place("CDG", "Europe/Paris")
        let dubai = try place("DXB", "Asia/Dubai")
        let delhi = try place("DEL", "Asia/Kolkata")
        let first = try Flight(departure: at(paris, 2028, 1, 1, 13), arrival: at(dubai, 2028, 1, 1, 23))
        let second = try Flight(departure: at(dubai, 2028, 1, 2, 7), arrival: at(delhi, 2028, 1, 2, 13))
        let trip = try Itinerary(flights: [first, second])
        let rest = try RestWindow(starts: at(dubai, 2028, 1, 2, 0), ends: at(dubai, 2028, 1, 2, 4))
        let entry = PlannedRest(window: rest, placement: .connection(index: 0))
        let timeline = try JourneyTimeline(itinerary: trip, rests: [entry])
        let before = timeline.at(first.departure.instant.addingTimeInterval(-1))
        XCTAssertEqual(before.activity, .beforeDeparture(first))
        XCTAssertEqual(before.nextClockEvent, first.departure)
        XCTAssertEqual(timeline.at(first.departure.instant).activity, .flight(first))
        XCTAssertEqual(timeline.at(first.arrival.instant).activity, .connection(trip.connections[0]))
        XCTAssertEqual(timeline.at(first.arrival.instant).nextRest, entry)
        XCTAssertEqual(timeline.at(rest.starts.instant).activeRest, entry)
        XCTAssertNil(timeline.at(rest.ends.instant).activeRest)
        XCTAssertEqual(timeline.at(second.departure.instant).activity, .flight(second))
        XCTAssertEqual(timeline.at(second.arrival.instant).activity, .atDestination(second.arrival))
        XCTAssertNil(timeline.at(second.arrival.instant).nextClockEvent)
        XCTAssertThrowsError(try JourneyTimeline(itinerary: trip, rests: [entry, entry])) {
            XCTAssertEqual($0 as? JourneyTimeline.Issue, .overlappingRest(index: 1))
        }
        let outside = PlannedRest(window: rest, placement: .onFlight(index: 1))
        XCTAssertThrowsError(try JourneyTimeline(itinerary: trip, rests: [outside])) {
            XCTAssertEqual($0 as? JourneyTimeline.Issue, .restDoesNotFit(index: 0))
        }
    }

    func testBadDatesAndConnectionsAreRejected() throws {
        let paris = try place("CDG", "Europe/Paris")
        let rome = try place("FCO", "Europe/Rome")
        let otherParisAirport = try place("ORY", "Europe/Paris")
        XCTAssertThrowsError(try at(paris, 2028, 2, 30, 9)) { XCTAssertEqual($0 as? PlannerError, .invalidLocalDate) }
        let first = try Flight(departure: at(rome, 2028, 1, 12, 16), arrival: at(paris, 2028, 1, 12, 18))
        let overlap = try Flight(departure: at(paris, 2028, 1, 12, 17), arrival: at(rome, 2028, 1, 12, 19))
        let wrongAirport = try Flight(departure: at(otherParisAirport, 2028, 1, 12, 19),
                                      arrival: at(rome, 2028, 1, 12, 21))
        XCTAssertThrowsError(try Itinerary(flights: [first, overlap])) {
            XCTAssertEqual($0 as? PlannerError, .flightsOutOfOrder(index: 1))
        }
        XCTAssertThrowsError(try Itinerary(flights: [first, wrongAirport])) {
            XCTAssertEqual($0 as? PlannerError, .disconnectedLegs(index: 1))
        }
    }
}

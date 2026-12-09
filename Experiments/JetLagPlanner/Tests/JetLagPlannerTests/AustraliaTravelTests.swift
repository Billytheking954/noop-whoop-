import Foundation
import XCTest
@testable import JetLagPlanner

final class AustraliaTravelTests: XCTestCase {
    private func place(_ id: String, _ zone: String) throws -> Place {
        try Place(id: id, name: id, zoneIdentifier: zone)
    }
    private func at(_ p: Place, _ y: Int, _ m: Int, _ d: Int, _ h: Int, _ minute: Int = 0,
                    choice: RepeatedTimeChoice? = nil) throws -> DatedLocalTime {
        DatedLocalTime(instant: try LocalClock(year: y, month: m, day: d, hour: h, minute: minute)
            .instant(at: p, repeatedTime: choice), place: p)
    }
    func testLondonSingaporeSydneyChristmasJourneyUsesActualInstants() throws {
        let lhr = try place("LHR", "Europe/London"), sin = try place("SIN", "Asia/Singapore")
        let syd = try place("SYD", "Australia/Sydney")
        let first = try Flight(departure: at(lhr, 2026, 12, 25, 20), arrival: at(sin, 2026, 12, 26, 16))
        let last = try Flight(departure: at(sin, 2026, 12, 26, 20), arrival: at(syd, 2026, 12, 27, 7))
        let itinerary = try Itinerary(flights: [first, last])
        XCTAssertEqual(first.elapsed, 12 * 3600)
        XCTAssertEqual(last.elapsed, 8 * 3600)
        XCTAssertEqual(itinerary.connections[0].elapsed, 4 * 3600)
        XCTAssertEqual(itinerary.elapsed, 24 * 3600)
        let timeline = try JourneyTimeline(itinerary: itinerary)
        XCTAssertEqual(timeline.at(first.arrival.instant).activity, .connection(itinerary.connections[0]))
        XCTAssertEqual(timeline.at(last.departure.instant).activity, .flight(last))
        XCTAssertEqual(timeline.at(last.arrival.instant).activity, .atDestination(last.arrival))
    }
    func testSydneyLosAngelesDateLineBothDirections() throws {
        let syd = try place("SYD", "Australia/Sydney"), lax = try place("LAX", "America/Los_Angeles")
        let east = try Flight(departure: at(syd, 2027, 1, 15, 12), arrival: at(lax, 2027, 1, 15, 6))
        let west = try Flight(departure: at(lax, 2027, 1, 15, 22), arrival: at(syd, 2027, 1, 17, 8))
        XCTAssertEqual(east.elapsed, 13 * 3600)
        XCTAssertEqual(west.elapsed, 15 * 3600)
        XCTAssertEqual(west.arrival.clock.day - west.departure.clock.day, 2)
    }
    func testSydneyAndLordHoweAutumnFoldsRequireAnExplicitChoice() throws {
        for (id, zone, hour, minutes) in [("SYD", "Australia/Sydney", 2, 60),
                                         ("LDH", "Australia/Lord_Howe", 1, 30)] {
            let p = try place(id, zone)
            XCTAssertThrowsError(try at(p, 2027, 4, 4, hour, 45)) {
                XCTAssertEqual($0 as? PlannerError, .ambiguousLocalTime)
            }
            let early = try at(p, 2027, 4, 4, hour, 45, choice: .earlier)
            let late = try at(p, 2027, 4, 4, hour, 45, choice: .later)
            XCTAssertEqual(late.instant.timeIntervalSince(early.instant), Double(minutes * 60))
        }
    }
    func testAustralianHalfHourZonesAreDateAware() throws {
        let adl = try place("ADL", "Australia/Adelaide"), drw = try place("DRW", "Australia/Darwin")
        XCTAssertEqual(try at(adl, 2027, 1, 1, 12).utcOffsetSeconds, 10 * 3600 + 1800)
        XCTAssertEqual(try at(adl, 2027, 7, 1, 12).utcOffsetSeconds, 9 * 3600 + 1800)
        XCTAssertEqual(try at(drw, 2027, 1, 1, 12).utcOffsetSeconds, 9 * 3600 + 1800)
    }
    func testSydneySpringGapIsRejected() throws {
        let syd = try place("SYD", "Australia/Sydney")
        XCTAssertThrowsError(try at(syd, 2027, 10, 3, 2, 30)) {
            XCTAssertEqual($0 as? PlannerError, .nonexistentLocalTime)
        }
    }
}

import Foundation

public enum PlannerError: Error, Equatable, Sendable {
    case invalidPlace
    case invalidLocalDate
    case nonexistentLocalTime
    case ambiguousLocalTime
    case invalidFlightDuration
    case emptyItinerary
    case flightsOutOfOrder(index: Int)
    case disconnectedLegs(index: Int)
    case invalidRestDuration
}

public enum RepeatedTimeChoice: Sendable {
    case earlier
    case later
}

public struct Place: Equatable, Sendable {
    public let id: String
    public let name: String
    public let zone: TimeZone

    public init(id: String, name: String, zoneIdentifier: String) throws {
        let id = id.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !name.isEmpty, zoneIdentifier.contains("/") || zoneIdentifier == "UTC",
              let zone = TimeZone(identifier: zoneIdentifier) else {
            throw PlannerError.invalidPlace
        }
        self.id = id
        self.name = name
        self.zone = zone
    }

    fileprivate var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }
}

/// A clock entry as written on a ticket, before it is resolved into an instant.
public struct LocalClock: Equatable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int
    public let hour: Int
    public let minute: Int

    public init(year: Int, month: Int, day: Int, hour: Int, minute: Int) {
        self.year = year
        self.month = month
        self.day = day
        self.hour = hour
        self.minute = minute
    }

    fileprivate var components: DateComponents {
        DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: 0)
    }

    public func instant(at place: Place, repeatedTime: RepeatedTimeChoice? = nil) throws -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        guard (1900...2100).contains(year), (1...12).contains(month),
              (1...31).contains(day), (0...23).contains(hour), (0...59).contains(minute),
              let nominal = utc.date(from: components),
              Self.read(nominal, calendar: utc) == self else { throw PlannerError.invalidLocalDate }

        let calendar = place.calendar
        // Resolve offsets around the wall time instead of assuming a repeated clock means a
        // one-hour shift. Foundation's repeated-time search can pick the same result twice for
        // a 30-minute fold. Round-trip each candidate through the named zone.
        let offsets = Set((-36...36).map { hour in
            place.zone.secondsFromGMT(for: nominal.addingTimeInterval(Double(hour) * 3_600))
        })
        let candidates = offsets.map { nominal.addingTimeInterval(-Double($0)) }
            .filter { Self.read($0, calendar: calendar) == self }
            .sorted()
        guard let first = candidates.first, let last = candidates.last else {
            throw PlannerError.nonexistentLocalTime
        }
        if first != last && repeatedTime == nil { throw PlannerError.ambiguousLocalTime }
        return repeatedTime == .later ? last : first
    }

    fileprivate static func read(_ instant: Date, calendar: Calendar) -> Self {
        Self(year: calendar.component(.year, from: instant),
             month: calendar.component(.month, from: instant),
             day: calendar.component(.day, from: instant),
             hour: calendar.component(.hour, from: instant),
             minute: calendar.component(.minute, from: instant))
    }
}

public struct DatedLocalTime: Equatable, Sendable {
    public let instant: Date
    public let place: Place

    public init(instant: Date, place: Place) {
        self.instant = instant
        self.place = place
    }

    public var clock: LocalClock { LocalClock.read(instant, calendar: place.calendar) }
    public var utcOffsetSeconds: Int { place.zone.secondsFromGMT(for: instant) }
    public func shown(at otherPlace: Place) -> Self { Self(instant: instant, place: otherPlace) }
}

public struct Flight: Equatable, Sendable {
    public let departure: DatedLocalTime
    public let arrival: DatedLocalTime

    public init(departure: DatedLocalTime, arrival: DatedLocalTime) throws {
        guard arrival.instant > departure.instant else { throw PlannerError.invalidFlightDuration }
        self.departure = departure
        self.arrival = arrival
    }

    public var elapsed: TimeInterval { arrival.instant.timeIntervalSince(departure.instant) }
}

public struct Connection: Equatable, Sendable {
    public let arrival: DatedLocalTime
    public let departure: DatedLocalTime
    public var elapsed: TimeInterval { departure.instant.timeIntervalSince(arrival.instant) }
}

/// Ordered, validated outbound flights. It never silently sorts a mistyped leg.
public struct Itinerary: Equatable, Sendable {
    public let flights: [Flight]

    public init(flights: [Flight]) throws {
        guard !flights.isEmpty else { throw PlannerError.emptyItinerary }
        for (index, pair) in zip(flights, flights.dropFirst()).enumerated() {
            guard pair.0.arrival.instant <= pair.1.departure.instant else {
                throw PlannerError.flightsOutOfOrder(index: index + 1)
            }
            let from = pair.0.arrival.place, to = pair.1.departure.place
            guard from.id == to.id, from.zone == to.zone else {
                throw PlannerError.disconnectedLegs(index: index + 1)
            }
        }
        self.flights = flights
    }

    public var connections: [Connection] {
        zip(flights, flights.dropFirst()).map {
            Connection(arrival: $0.arrival, departure: $1.departure)
        }
    }

    public var elapsed: TimeInterval {
        flights[flights.count - 1].arrival.instant.timeIntervalSince(flights[0].departure.instant)
    }

    /// The civil clock difference on arrival. It is not a suggested body-clock shift.
    public var arrivalClockDifferenceSeconds: Int {
        let destination = flights[flights.count - 1].arrival
        let origin = flights[0].departure.place
        return destination.utcOffsetSeconds - origin.zone.secondsFromGMT(for: destination.instant)
    }
}

/// An optional, user-selected window, never an automatically prescribed sleep target.
public struct RestWindow: Equatable, Sendable {
    public let starts: DatedLocalTime
    public let ends: DatedLocalTime

    public init(starts: DatedLocalTime, ends: DatedLocalTime) throws {
        guard starts.place == ends.place, ends.instant > starts.instant else {
            throw PlannerError.invalidRestDuration
        }
        self.starts = starts
        self.ends = ends
    }

    public var elapsed: TimeInterval { ends.instant.timeIntervalSince(starts.instant) }

    public func fits(in connection: Connection) -> Bool {
        starts.place.id == connection.arrival.place.id
            && starts.place.zone == connection.arrival.place.zone
            && starts.instant >= connection.arrival.instant
            && ends.instant <= connection.departure.instant
    }
}

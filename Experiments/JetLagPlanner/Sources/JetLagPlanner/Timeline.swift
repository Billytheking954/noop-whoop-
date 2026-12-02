import Foundation

/// User-selected rest can be skipped without moving any ticket time.
public struct PlannedRest: Equatable, Sendable {
    public enum Placement: Equatable, Sendable {
        case connection(index: Int)
        case onFlight(index: Int)
    }

    public let window: RestWindow
    public let placement: Placement

    public init(window: RestWindow, placement: Placement) {
        self.window = window
        self.placement = placement
    }
}

public struct JourneyTimeline: Sendable {
    public enum Issue: Error, Equatable {
        case restDoesNotFit(index: Int)
        case overlappingRest(index: Int)
    }

    public enum Activity: Equatable, Sendable {
        case beforeDeparture(Flight)
        case flight(Flight)
        case connection(Connection)
        case atDestination(DatedLocalTime)
    }

    public struct State: Equatable, Sendable {
        public let activity: Activity
        public let activeRest: PlannedRest?
        public let nextRest: PlannedRest?
        public let nextClockEvent: DatedLocalTime?
    }

    public let itinerary: Itinerary
    public let rests: [PlannedRest]
    private let connections: [Connection]

    public init(itinerary: Itinerary, rests: [PlannedRest] = []) throws {
        let connections = itinerary.connections
        for (index, rest) in rests.enumerated() {
            let window = rest.window
            switch rest.placement {
            case .connection(let i):
                guard connections.indices.contains(i), window.fits(in: connections[i]) else {
                    throw Issue.restDoesNotFit(index: index)
                }
            case .onFlight(let i):
                guard itinerary.flights.indices.contains(i) else { throw Issue.restDoesNotFit(index: index) }
                let flight = itinerary.flights[i]
                let zone = window.starts.place.zone
                guard (zone == flight.departure.place.zone || zone == flight.arrival.place.zone
                        || zone == itinerary.flights[itinerary.flights.count - 1].arrival.place.zone),
                      window.starts.instant >= flight.departure.instant,
                      window.ends.instant <= flight.arrival.instant else {
                    throw Issue.restDoesNotFit(index: index)
                }
            }
        }

        let ordered = rests.enumerated().sorted { $0.element.window.starts.instant < $1.element.window.starts.instant }
        for (previous, next) in zip(ordered, ordered.dropFirst()) {
            guard previous.element.window.ends.instant <= next.element.window.starts.instant else {
                throw Issue.overlappingRest(index: next.offset)
            }
        }

        self.itinerary = itinerary
        self.connections = connections
        self.rests = ordered.map(\.element)
    }

    /// Uses an injected instant so the UI never depends on the device's current time zone.
    public func at(_ now: Date) -> State {
        let flights = itinerary.flights
        let active = rests.first { $0.window.starts.instant <= now && now < $0.window.ends.instant }
        let next = rests.first { $0.window.starts.instant > now }
        func state(_ activity: Activity, _ clock: DatedLocalTime?) -> State {
            State(activity: activity, activeRest: active, nextRest: next, nextClockEvent: clock)
        }
        if now < flights[0].departure.instant { return state(.beforeDeparture(flights[0]), flights[0].departure) }
        for (i, flight) in flights.enumerated() {
            if now < flight.arrival.instant {
                if now < flight.departure.instant { return state(.connection(connections[i - 1]), flight.departure) }
                return state(.flight(flight), flight.arrival)
            }
        }
        return state(.atDestination(flights[flights.count - 1].arrival), nil)
    }
}

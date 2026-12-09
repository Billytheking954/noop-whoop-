import Foundation

/// An isolated local document store. The caller chooses its private application directory.
/// Saves and imports validate before atomically replacing the previous file.
public actor ItineraryStore {
    public enum Failure: Error, Equatable {
        case unsupportedVersion(Int)
        case invalidTimestamp
        case invalidFileURL
    }

    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Missing files mean no saved plan. Corruption and unknown versions are errors, never resets.
    public func load() throws -> JourneyTimeline? {
        guard fileURL.isFileURL else { throw Failure.invalidFileURL }
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        return try Self.decode(Data(contentsOf: fileURL))
    }

    public func save(_ timeline: JourneyTimeline) throws {
        guard fileURL.isFileURL else { throw Failure.invalidFileURL }
        let data = try JSONEncoder().encode(Document(timeline))
        _ = try Self.decode(data)
        try data.write(to: fileURL, options: .atomic)
    }

    /// Import only after full decoding and domain validation; rejected bytes leave the file untouched.
    public func importDocument(_ data: Data) throws {
        try save(Self.decode(data))
    }

    public nonisolated static func decode(_ data: Data) throws -> JourneyTimeline {
        // Read the version before the payload so future schemas fail explicitly.
        let version = try JSONDecoder().decode(Version.self, from: data).version
        guard version == 1 else { throw Failure.unsupportedVersion(version) }
        return try JSONDecoder().decode(Document.self, from: data).timeline()
    }

    /// The original version-one format, also used inside the experimental travel document.
    public nonisolated static func encode(_ timeline: JourneyTimeline) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Document(timeline))
        _ = try decode(data)
        return data
    }

    private struct Version: Decodable {
        let version: Int
    }

    private struct Endpoint: Codable {
        let secondsSince1970: Double
        let placeID: String
        let placeName: String
        let zoneIdentifier: String

        init(_ value: DatedLocalTime) {
            secondsSince1970 = value.instant.timeIntervalSince1970
            placeID = value.place.id
            placeName = value.place.name
            zoneIdentifier = value.place.zone.identifier
        }

        func value() throws -> DatedLocalTime {
            // Keep persisted instants within the ticket entry's supported civil-date range.
            guard secondsSince1970.isFinite,
                  (-2_208_988_800..<4_133_980_800).contains(secondsSince1970) else {
                throw Failure.invalidTimestamp
            }
            let place = try Place(id: placeID, name: placeName, zoneIdentifier: zoneIdentifier)
            return DatedLocalTime(instant: Date(timeIntervalSince1970: secondsSince1970), place: place)
        }
    }

    private struct Leg: Codable {
        let departure: Endpoint
        let arrival: Endpoint

        init(_ flight: Flight) {
            departure = Endpoint(flight.departure)
            arrival = Endpoint(flight.arrival)
        }

        func value() throws -> Flight {
            try Flight(departure: departure.value(), arrival: arrival.value())
        }
    }

    private struct Rest: Codable {
        enum Kind: String, Codable { case connection, onFlight }
        let starts: Endpoint
        let ends: Endpoint
        let kind: Kind
        let index: Int

        init(_ rest: PlannedRest) {
            starts = Endpoint(rest.window.starts)
            ends = Endpoint(rest.window.ends)
            switch rest.placement {
            case .connection(let index): kind = .connection; self.index = index
            case .onFlight(let index): kind = .onFlight; self.index = index
            }
        }

        func value() throws -> PlannedRest {
            let window = try RestWindow(starts: starts.value(), ends: ends.value())
            let placement: PlannedRest.Placement = kind == .connection
                ? .connection(index: index) : .onFlight(index: index)
            return PlannedRest(window: window, placement: placement)
        }
    }

    private struct Document: Codable {
        let version: Int
        let flights: [Leg]
        let rests: [Rest]

        init(_ timeline: JourneyTimeline) {
            version = 1
            flights = timeline.itinerary.flights.map(Leg.init)
            rests = timeline.rests.map(Rest.init)
        }

        func timeline() throws -> JourneyTimeline {
            let itinerary = try Itinerary(flights: flights.map { try $0.value() })
            return try JourneyTimeline(itinerary: itinerary, rests: rests.map { try $0.value() })
        }
    }
}

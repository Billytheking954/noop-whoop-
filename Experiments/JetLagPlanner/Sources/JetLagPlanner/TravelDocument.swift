import Foundation

public struct TravelFeedback: Codable, Equatable, Sendable {
    public enum Outcome: String, Codable, Sendable { case completed, skipped }
    public let adviceID: String
    public let kind: TravelAdvice.Kind
    public let outcome: Outcome
    public let at: Date
    public init(advice: TravelAdvice, outcome: Outcome, at: Date) {
        adviceID = advice.id; kind = advice.kind; self.outcome = outcome; self.at = at
    }
}

/// Separate from the health database and its backup contract. Contains the original v1 itinerary
/// verbatim, preferences, recorded-sleep inputs, bounded recommendation history and latest advice.
public struct TravelDocument: Codable, Sendable {
    public let version: Int
    public var itineraryData: Data
    public var settings: TravelSettings
    public var sleeps: [TravelSleep]
    public var plan: TravelPlan?
    public var history: [TravelAdvice]
    public var feedback: [TravelFeedback]

    public init(timeline: JourneyTimeline, settings: TravelSettings, sleeps: [TravelSleep] = []) throws {
        version = 1; itineraryData = try ItineraryStore.encode(timeline); self.settings = settings
        self.sleeps = sleeps; plan = nil; history = []; feedback = []
        try validate()
    }
    public func timeline() throws -> JourneyTimeline { try ItineraryStore.decode(itineraryData) }

    public func validate() throws {
        guard version == 1 else { throw TravelFailure.unsupportedVersion(version) }
        let timeline = try timeline()
        guard timeline.itinerary.flights.count <= 24, timeline.itinerary.elapsed <= 180 * 86400,
              sleeps.count <= 100, history.count <= 200, feedback.count <= 200,
              feedback.allSatisfy({ $0.at.timeIntervalSince1970.isFinite }) else { throw TravelFailure.excessiveJourney }
        try settings.validate()
        for sleep in sleeps { try sleep.validate() }
        try plan?.validate()
        guard history.allSatisfy({ $0.start < $0.end && TimeZone(identifier: $0.zoneIdentifier) != nil }) else {
            throw TravelFailure.invalidPlan
        }
    }

    public mutating func recalculate(now: Date) throws {
        let old = plan
        let replacement = try AdaptiveSchedule.make(timeline: timeline(), settings: settings, sleeps: sleeps,
                                                    now: now, previous: old, feedback: feedback)
        if replacement != old {
            let past = history + (old?.advice.filter { $0.start <= now } ?? [])
            var ids = Set<String>()
            history = Array(past.reversed().filter { ids.insert($0.id).inserted }.prefix(200).reversed())
            plan = replacement
        }
        if !settings.usesCaffeine {
            history.removeAll { $0.kind == .caffeine || $0.kind == .avoidCaffeine }
        }
        try validate()
    }
}

public actor TravelDocumentStore {
    public enum Failure: Error { case invalidFile, tooLarge }
    private let fileURL: URL
    public init(fileURL: URL) { self.fileURL = fileURL }

    public func recalculate(_ document: TravelDocument, now: Date) throws -> TravelDocument {
        var candidate = document
        try candidate.recalculate(now: now)
        return candidate
    }
    public func load() throws -> TravelDocument? {
        guard fileURL.isFileURL else { throw Failure.invalidFile }
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let size = try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 4_000_000 else { throw Failure.tooLarge }
        return try Self.decode(Data(contentsOf: fileURL))
    }
    public func save(_ document: TravelDocument) throws {
        guard fileURL.isFileURL else { throw Failure.invalidFile }
        let data = try Self.encode(document)
        try data.write(to: fileURL, options: .atomic)
    }
    public nonisolated static func encode(_ document: TravelDocument) throws -> Data {
        try document.validate()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(document)
        guard data.count <= 4_000_000 else { throw Failure.tooLarge }
        return data
    }
    public nonisolated static func decode(_ data: Data) throws -> TravelDocument {
        guard data.count <= 4_000_000 else { throw Failure.tooLarge }
        struct Version: Decodable { let version: Int }
        let version = try JSONDecoder().decode(Version.self, from: data).version
        guard version == 1 else { throw TravelFailure.unsupportedVersion(version) }
        let document = try JSONDecoder().decode(TravelDocument.self, from: data)
        try document.validate()
        return document
    }

    /// Explicit import also accepts the original isolated v1 itinerary. A damaged new travel
    /// document never falls back to an empty legacy plan. Normal on-disk loading remains strict.
    public nonisolated static func decodeImport(_ data: Data) throws -> TravelDocument {
        guard data.count <= 4_000_000 else { throw Failure.tooLarge }
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if object?["itineraryData"] != nil { return try decode(data) }
        guard object?["flights"] != nil, object?["rests"] != nil else { return try decode(data) }
        let timeline = try ItineraryStore.decode(data)
        return try TravelDocument(timeline: timeline,
            settings: TravelSettings(homeZone: timeline.itinerary.flights[0].departure.place.zone.identifier))
    }
}

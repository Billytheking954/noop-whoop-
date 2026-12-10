import Foundation

/// Shared immutable app/widget snapshot: no SQLite access, networking or physiology calculation.
public struct TravelWidgetSnapshot: Codable, Equatable, Sendable {
    public let plan: TravelPlan
    public let destination: String
    public let destinationZone: String
    /// Optional so existing v1 widget snapshots still decode after an in-place upgrade.
    public let adviceContexts: [String: String]?
    public init(plan: TravelPlan, destination: String, destinationZone: String,
                timeline: JourneyTimeline? = nil) {
        self.plan = plan; self.destination = destination; self.destinationZone = destinationZone
        adviceContexts = timeline.map { journey in
            var contexts: [String: String] = [:]
            for advice in plan.advice {
                if let context = Self.context(for: advice, in: journey) { contexts[advice.id] = context }
            }
            return contexts
        }
    }

    /// Only label a location when the entire recommendation lies within that journey phase.
    public static func context(for advice: TravelAdvice, in timeline: JourneyTimeline) -> String? {
        let flights = timeline.itinerary.flights
        if let flight = flights.first(where: { $0.departure.instant <= advice.start && advice.end <= $0.arrival.instant }) {
            return flight.departure.place.name + " → " + flight.arrival.place.name
        }
        if let connection = timeline.itinerary.connections.first(where: { $0.arrival.instant <= advice.start && advice.end <= $0.departure.instant }) {
            return connection.arrival.place.name
        }
        if let first = flights.first, advice.end <= first.departure.instant { return first.departure.place.name }
        if let last = flights.last, advice.start >= last.arrival.instant { return last.arrival.place.name }
        return nil
    }

    public func primaryAdvice(at now: Date) -> TravelAdvice? {
        let active = plan.active(at: now)
        let priority: [TravelAdvice.Kind] = [.sleep, .rest, .sleepPreparation, .seekLight, .avoidLight,
                                             .breakfast, .lunch, .dinner, .caffeine, .avoidCaffeine,
                                             .stayAwake, .hydration]
        return priority.compactMap { kind in active.first { $0.kind == kind } }.first ?? plan.next(at: now)
    }

    public func followingAdvice(at now: Date) -> TravelAdvice? {
        guard let primary = primaryAdvice(at: now) else { return nil }
        return plan.next(at: max(now, primary.start))
    }
    public func boundaries(after now: Date, limit: Int = 64) -> [Date] {
        guard now < plan.validUntil else { return [] }
        let dates = plan.advice.flatMap { [$0.start, $0.end] } + [plan.validUntil]
        return Array(Set(dates.filter { $0 > now })).sorted().prefix(max(0, limit)).map { $0 }
    }
}

public struct TravelReminder: Equatable, Sendable {
    public let id: String
    public let fire: Date
    public let advice: TravelAdvice
}

public enum TravelDelivery {
    public static let prefix = "noop.jetlag."
    /// At most twelve starts in the next two days; reserve four of iOS's 64 pending slots. Never
    /// interrupt scheduled sleep for other advice. Sleep preparation has its own interval. Absolute UTC triggers survive device-zone changes.
    public static func reminders(plan: TravelPlan, now: Date, otherPendingCount: Int, retaining pending: [String: Date] = [:]) -> [TravelReminder] {
        let sleep = plan.advice.filter { $0.kind == .sleep || $0.kind == .rest }
        let count = max(0, min(12, 60 - max(0, otherPendingCount)))
        guard now < plan.validUntil else { return [] }
        return plan.advice.compactMap { advice -> TravelReminder? in
            guard [.sleep, .seekLight, .avoidLight, .avoidCaffeine, .sleepPreparation].contains(advice.kind),
                  !plan.acknowledgedAdviceIDs.contains(advice.id) else { return nil }
            // Calendar triggers store whole seconds. Compare that exact instant on reopen, including
            // plans whose bounded sleep correction produced a fractional-second target.
            let rawFire = advice.start
            let fire = Date(timeIntervalSince1970: floor(rawFire.timeIntervalSince1970))
            let id = prefix + TravelFingerprint.of(Data(advice.id.utf8))
            guard fire > now, (fire > now.addingTimeInterval(60) || pending[id] == fire),
                  fire < now.addingTimeInterval(48 * 3600),
                  !sleep.contains(where: { $0.id != advice.id && $0.start <= fire && fire < $0.end }) else { return nil }
            return TravelReminder(id: id, fire: fire, advice: advice)
        }.sorted { $0.fire == $1.fire ? $0.id < $1.id : $0.fire < $1.fire }.prefix(count).map { $0 }
    }

    public static func utcComponents(for instant: Date) -> DateComponents {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var parts = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: instant)
        parts.calendar = cal; parts.timeZone = cal.timeZone
        return parts
    }
}

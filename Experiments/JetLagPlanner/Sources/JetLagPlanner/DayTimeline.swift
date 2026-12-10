import Foundation

/// Presentation only. Browsing uses one explicitly named zone; event instants and saved IDs never move.
public struct TravelDayTimeline: Sendable {
    public let calendar: Calendar
    public let dates: [Date]
    public let advice: [TravelAdvice]

    public init(timeline: JourneyTimeline, plan: TravelPlan?, history: [TravelAdvice] = [], now: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TravelTimelineClock.zone(at: now, in: timeline).zone
        self.calendar = calendar
        let current = plan?.advice ?? []
        // A changed zone or flight-boundary split changes IDs. Retain the original history on disk,
        // but display only the authoritative replacement for an overlapping recommendation.
        let archived = history.filter { old in
            !current.contains { $0.kind == old.kind && $0.start < old.end && old.start < $0.end }
        }
        var byID = Dictionary(archived.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        for item in plan?.advice ?? [] { byID[item.id] = item }
        advice = byID.values.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
        // Imported history is retained verbatim but must not expand the day selector to thousands
        // of years. Keep browsing within a year either side of today; this also bounds view work
        // when reopening an archived itinerary. No advice instants or stored history are changed.
        let lower = calendar.date(byAdding: .year, value: -1, to: now)!
        let upper = calendar.date(byAdding: .year, value: 1, to: now)!
        let first = max(lower, ([now, timeline.itinerary.flights.first!.departure.instant] + advice.map(\.start)).min()!)
        let last = min(upper, ([now, timeline.itinerary.flights.last!.arrival.instant] + advice.map { $0.end.addingTimeInterval(-0.001) }).max()!)
        var days: [Date] = []
        var date = calendar.startOfDay(for: first)
        let end = calendar.startOfDay(for: last)
        while date <= end {
            days.append(date)
            date = calendar.date(byAdding: .day, value: 1, to: date)!
        }
        dates = days
    }

    public func selectedDate(_ selection: Date?, now: Date) -> Date {
        let day = calendar.startOfDay(for: selection ?? now)
        return min(dates.last!, max(dates.first!, day))
    }

    public func recommendations(on date: Date) -> [TravelAdvice] {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start)!
        return advice.filter { $0.start < end && start < $0.end }
    }
}

public enum TravelRecommendationState: String, Sendable {
    case current = "Now", upcoming = "Upcoming", elapsed = "Ended"
    case completed = "Completed", skipped = "Skipped", expired = "Update needed"
    case previous = "Previous recommendation"

    public static func resolve(_ advice: TravelAdvice, at now: Date, validUntil: Date,
                               feedback: [TravelFeedback], historical: Bool = false) -> Self {
        if let recorded = feedback.last(where: { $0.adviceID == advice.id }) {
            return recorded.outcome == .completed ? .completed : .skipped
        }
        if historical { return .previous }
        if advice.end <= now { return .elapsed }
        if now >= validUntil { return .expired }
        return advice.start <= now ? .current : .upcoming
    }
}

/// Local event clocks, independent of the schedule's target zone. Flights use destination time.
public enum TravelTimelineClock {
    public static func zone(at instant: Date, in timeline: JourneyTimeline) -> (zone: TimeZone, inFlight: Bool) {
        if let flight = timeline.itinerary.flights.first(where: { $0.departure.instant <= instant && instant < $0.arrival.instant }) {
            return (flight.arrival.place.zone, true)
        }
        return (AdaptiveSchedule.place(at: instant, in: timeline).zone, false)
    }

    public static func zoneLabel(_ zone: TimeZone, at date: Date) -> String {
        let city = String(zone.identifier.split(separator: "/").last ?? Substring(zone.identifier)).replacingOccurrences(of: "_", with: " ")
        let seconds = zone.secondsFromGMT(for: date)
        let offset = String(format: "UTC%@%02d:%02d", seconds < 0 ? "−" : "+", abs(seconds) / 3600, abs(seconds) / 60 % 60)
        return city + " · " + offset
    }

    public static func range(_ advice: TravelAdvice, timeline: JourneyTimeline, browsingDay: Date,
                             calendar: Calendar) -> String {
        return range(advice)
    }

    public static func range(_ advice: TravelAdvice) -> String {
        guard let zone = TimeZone(identifier: advice.zoneIdentifier) else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "d MMM HH:mm"
        return formatter.string(from: advice.start) + "–" + formatter.string(from: advice.end) +
            " · " + zoneLabel(zone, at: advice.start) +
            (zone.secondsFromGMT(for: advice.start) == zone.secondsFromGMT(for: advice.end) ? "" :
                " → " + zoneLabel(zone, at: advice.end))
    }
}

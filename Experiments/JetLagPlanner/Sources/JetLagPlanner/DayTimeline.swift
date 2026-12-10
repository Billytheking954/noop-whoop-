import Foundation

/// Presentation only. Browsing uses one explicitly named zone; event instants and saved IDs never move.
public struct TravelDayTimeline: Sendable {
    public let calendar: Calendar
    public let dates: [Date]
    public let advice: [TravelAdvice]

    public init(timeline: JourneyTimeline, plan: TravelPlan?, history: [TravelAdvice] = [], now: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = AdaptiveSchedule.place(at: now, in: timeline).zone
        self.calendar = calendar
        var byID = Dictionary(history.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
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
        let start = zone(at: advice.start, in: timeline)
        let end = zone(at: advice.end.addingTimeInterval(-0.001), in: timeline)
        func stamp(_ date: Date, zone: TimeZone) -> String {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = zone; f.calendar = Calendar(identifier: .gregorian)
            // Include the local date whenever it differs from the selected date, even across zones.
            let local = f.calendar.dateComponents(in: zone, from: date)
            let selected = calendar.dateComponents([.year, .month, .day], from: browsingDay)
            let same = local.year == selected.year && local.month == selected.month && local.day == selected.day
            f.dateFormat = same ? "HH:mm" : "d MMM HH:mm"
            return f.string(from: date)
        }
        let sameZone = start.zone == end.zone && start.zone.secondsFromGMT(for: advice.start) == end.zone.secondsFromGMT(for: advice.end)
        if sameZone {
            return stamp(advice.start, zone: start.zone) + "–" + stamp(advice.end, zone: end.zone) + " · " + zoneLabel(start.zone, at: advice.start)
        }
        return stamp(advice.start, zone: start.zone) + " · " + zoneLabel(start.zone, at: advice.start) + " → " +
            stamp(advice.end, zone: end.zone) + " · " + zoneLabel(end.zone, at: advice.end)
    }
}

import Foundation

/// Presentation only. Day labels are calendar dates; each recommendation uses its own itinerary clock.
public struct TravelDayTimeline: Sendable {
    public let calendar: Calendar
    public let dates: [Date]
    public let advice: [TravelAdvice]

    public init(timeline: JourneyTimeline, plan: TravelPlan?, history: [TravelAdvice] = [], now: Date, usesCaffeine _: Bool = true) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TravelTimelineClock.zone(at: now, in: timeline).zone
        self.calendar = calendar
        let current = plan?.advice ?? []
        // A changed zone or flight-boundary split changes IDs. Retain the original history on disk,
        // but display only the authoritative replacement for an overlapping recommendation.
        let archived = history.filter { old in
            // Retired instructions must never compete with live guidance. For elapsed
            // history, keep compatible context (e.g. meals while awake) but no contradictions.
            if plan != nil && old.end > now { return false }
            return !current.contains { item in
                guard item.start < old.end, old.start < item.end else { return false }
                if item.kind == old.kind { return true }
                let kinds = [old.kind, item.kind]
                if kinds.contains(.sleep) || kinds.contains(.rest) { return true }
                if kinds.contains(.seekLight) && kinds.contains(.avoidLight) { return true }
                return kinds.contains(.sleepPreparation) &&
                    kinds.contains { [.breakfast, .lunch, .dinner, .seekLight].contains($0) }
            }
        }
        var byID = Dictionary(archived.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        for item in plan?.advice ?? [] { byID[item.id] = item }
        advice = byID.values.filter { !$0.kind.isCaffeine }.sorted(by: TravelAdvice.chronological)
        // Imported history is retained verbatim but must not expand the day selector to thousands
        // of years. Keep browsing within a year either side of today; this also bounds view work
        // when reopening an archived itinerary. No advice instants or stored history are changed.
        let lower = calendar.date(byAdding: .year, value: -1, to: now)!
        let upper = calendar.date(byAdding: .year, value: 1, to: now)!
        // Project local date labels into the browsing calendar without converting their clock time.
        func dayLabel(_ instant: Date, zone: TimeZone) -> Date {
            var local = calendar; local.timeZone = zone
            return calendar.date(from: local.dateComponents([.year, .month, .day], from: instant))!
        }
        let first = max(lower, ([now, dayLabel(timeline.itinerary.flights.first!.departure.instant,
            zone: timeline.itinerary.flights.first!.departure.place.zone)] + advice.map {
                dayLabel($0.start, zone: TimeZone(identifier: $0.zoneIdentifier)!) }).min()!)
        let last = min(upper, ([now, dayLabel(timeline.itinerary.flights.last!.arrival.instant,
            zone: timeline.itinerary.flights.last!.arrival.place.zone)] + advice.map {
                dayLabel($0.end.addingTimeInterval(-0.001), zone: TimeZone(identifier: $0.zoneIdentifier)!) }).max()!)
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
        advice.filter { item in
            let interval = localDay(on: date, for: item)
            return item.start < interval.end && interval.start < item.end
        }
    }

    public func continuesFromPreviousDay(_ item: TravelAdvice, on date: Date) -> Bool {
        item.start < localDay(on: date, for: item).start
    }

    private func localDay(on date: Date, for item: TravelAdvice) -> DateInterval {
        var local = calendar
        local.timeZone = TimeZone(identifier: item.zoneIdentifier)!
        let start = local.date(from: calendar.dateComponents([.year, .month, .day], from: date))!
        return local.dateInterval(of: .day, for: start)!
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
        return city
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
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
        let crossesMidnight = !calendar.isDate(advice.start, inSameDayAs: advice.end)
        let changesOffset = zone.secondsFromGMT(for: advice.start) != zone.secondsFromGMT(for: advice.end)
        // Show abbreviations only across a clock change, where repeated hours need disambiguation.
        formatter.dateFormat = "d MMM HH:mm" + (changesOffset ? " z" : "")
        let start = formatter.string(from: advice.start)
        formatter.dateFormat = (crossesMidnight ? "d MMM HH:mm" : "HH:mm") + (changesOffset ? " z" : "")
        return start + "–" + formatter.string(from: advice.end) +
            " · " + zoneLabel(zone, at: advice.start)
    }
}

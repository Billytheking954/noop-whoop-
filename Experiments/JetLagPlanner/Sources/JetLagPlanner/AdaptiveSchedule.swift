import Foundation

/// Transparent, conservative experimental scheduling. Bounds are engineering policies, not measured
/// adaptation rates. Sleep timing is an uncertain proxy: no DLMO/CBTmin or treatment claim is made.
/// Scientific rationale and deliberate limitations: docs/audits/jetlag-scientific-validation-20261209.md.
public enum AdaptiveSchedule {
    private static let day: TimeInterval = 86400
    private struct Span { var start: Date; var end: Date }

    public static func make(timeline: JourneyTimeline, settings: TravelSettings,
                            sleeps: [TravelSleep], now: Date, previous: TravelPlan? = nil,
                            feedback: [TravelFeedback] = []) throws -> TravelPlan {
        try settings.validate()
        for sleep in sleeps { try sleep.validate() }
        let flights = timeline.itinerary.flights
        guard flights.count <= 24, timeline.itinerary.elapsed <= 180 * day,
              now.timeIntervalSince1970.isFinite else { throw TravelFailure.excessiveJourney }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let recent = mainSleeps(sleeps, now: now, homeZone: settings.homeZone)
        let itineraryData = try ItineraryStore.encode(timeline)
        var keyData = itineraryData
        var trajectorySettings = settings
        trajectorySettings.notifications = false
        trajectorySettings.usesCaffeine = false
        keyData.append(try encoder.encode(trajectorySettings))
        let configurationKey = TravelFingerprint.of(keyData)
        let previous = previous?.configurationKey == configurationKey ? previous : nil
        // Rebuild cached advice on upgrade while retaining the same wake trajectory.
        keyData.append(Data("schedule-transfer-v4".utf8))
        keyData.append(try encoder.encode(settings.usesCaffeine))
        keyData.append(try encoder.encode(recent))
        // Short transfer sleeps can affect recovery without counting as habitual nights.
        keyData.append(try encoder.encode(sleeps.filter {
            $0.end <= now && $0.end > flights[0].departure.instant && $0.start < flights.last!.arrival.instant
        }))
        keyData.append(try encoder.encode(feedback))
        // Reopening on the same UTC day does not apply another daily step. All event times are absolute.
        keyData.append(Data(String(Int(now.timeIntervalSince1970 / day)).utf8))
        let key = TravelFingerprint.of(keyData)
        if let previous, previous.inputKey == key, now < previous.validUntil,
           !previous.advice.contains(where: { $0.kind.isCaffeine }) {
            try previous.validate()
            return previous
        }

        let origin = flights[0].departure.place
        let latest = recent.last
        let baselineMinutes = wakeCenter(recent, fallbackZone: settings.homeZone) ?? Double(settings.wakeMinutes)
        let variability = wakeVariability(recent, center: baselineMinutes, fallbackZone: settings.homeZone)
        let sleepDebt = recent.suffix(3).isEmpty ? 0 :
            recent.suffix(3).map(\.hours).reduce(0, +) / Double(recent.suffix(3).count)
        let duration = min(12, max(settings.ageGroup.minimumSleepHours, settings.sleepHours) +
                           (sleepDebt > 0 && sleepDebt < settings.ageGroup.minimumSleepHours ? 0.5 : 0))
        let start = max(now.addingTimeInterval(-day), flights[0].departure.instant.addingTimeInterval(-3 * day))
        let finish = min(start.addingTimeInterval(42 * day),
                         max(now.addingTimeInterval(7 * day), flights.last!.arrival.instant.addingTimeInterval(10 * day)))
        var anchor = latest?.end ?? wallTime(near: now, minutes: baselineMinutes, zone: origin.zone)
        // Prior proposed timing prevents an arbitrary reset when one new night differs. This blend is
        // a bounded scheduling continuity policy; it does not estimate how far the body clock shifted.
        if let previous, let old = previous.days.min(by: {
            abs($0.wake.timeIntervalSince(anchor)) < abs($1.wake.timeIntervalSince(anchor))
        }), previous.lastSleepEnd != latest?.end, latest != nil,
           abs(old.wake.timeIntervalSince(anchor)) < 12 * 3600 {
            let correction = max(-900, min(900, old.wake.timeIntervalSince(anchor) * 0.25))
            anchor = anchor.addingTimeInterval(correction)
        }
        var alreadyScheduled = false
        var preservedFirstShift: Double?
        if let previous, previous.lastSleepEnd == latest?.end,
           let old = previous.days.first(where: { $0.wake >= start.addingTimeInterval(-3600) }) {
            anchor = old.wake
            alreadyScheduled = true
            preservedFirstShift = old.shiftMinutes
        }
        if !alreadyScheduled {
            while anchor < start { anchor = anchor.addingTimeInterval(day) }
            while anchor.addingTimeInterval(-day) >= start { anchor = anchor.addingTimeInterval(-day) }
        }

        let fresh = latest.map { now.timeIntervalSince($0.end) <= 48 * 3600 } ?? false
        let missedLight = feedback.contains { ($0.kind == .seekLight || $0.kind == .avoidLight) &&
            $0.outcome == .skipped && $0.at <= now && now.timeIntervalSince($0.at) < day }
        let lastZones = recent.suffix(3).compactMap(\.zoneIdentifier)
        let stableZone = lastZones.count == 3 && Set(lastZones).count == 1
        let lightEligible = settings.ageGroup.supportsTimedLight && !settings.cautiousMode &&
            recent.count >= 3 && variability <= 90 && fresh && !missedLight && stableZone
        var notes = ["Experimental schedule; sleep timing is not a measured circadian phase. Follow tiredness and safety needs before the plan."]
        if !lightEligible { notes.append("Targeted light timing is withheld. It requires adult safety settings and at least three stable, recent nights in one known zone. Sleep guidance is shown only when age-appropriate.") }
        if recent.contains(where: { $0.zoneIdentifier == nil }) {
            notes.append("Some recording time zones are unknown. Home time is used only for the habitual-time summary; no acquisition zone is reconstructed.")
        }
        if missedLight { notes.append("A recent light recommendation was skipped. Targeted light is paused for a day; new sleep records can inform the next schedule. Completing a recommendation is not treated as proof of adaptation.") }
        if settings.ageGroup == .child || settings.ageGroup == .teen || settings.ageGroup == .unknown {
            notes.append("No targeted phase shifting for children, teenagers or an unconfirmed age. Younger children need an individual sleep plan with a parent and clinician.")
        }
        if settings.ageGroup == .olderAdult {
            notes.append("Use smaller schedule changes and protect sleep. Consider medication, eye conditions, and falls with a clinician; age does not establish a personal adaptation rate.")
        }
        if settings.ageGroup == .child {
            notes.append("For children under 13, only ticket times and user-selected rests are supported. Sleep needs vary widely; no automatic sleep or light schedule is prescribed.")
        }
        if settings.ageGroup == .unknown {
            notes.append("Confirm an age group in Travel preferences before automatic sleep guidance is enabled. Ticket times and user-selected rests remain available.")
        }

        var days: [TravelScheduleDay] = []
        var wake = anchor
        while wake < finish && days.count < 44 {
            let place = targetPlace(timeline, at: wake)
            let target = wallTime(near: wake, minutes: Double(settings.wakeMinutes), zone: place.zone)
            let difference = wrappedMinutes(target.timeIntervalSince(wake) / 60)
            let adult = settings.ageGroup.supportsTimedLight
            let bound: Double = settings.ageGroup == .olderAdult || settings.cautiousMode ? 30 :
                (difference < 0 ? 45 : 60)
            let step = adult && !(alreadyScheduled && days.isEmpty) ? max(-bound, min(bound, difference)) : 0
            wake = wake.addingTimeInterval(step * 60)
            days.append(TravelScheduleDay(wake: wake, sleepHours: duration,
                                          zoneIdentifier: place.zone.identifier,
                                          shiftMinutes: days.isEmpty ? (preservedFirstShift ?? step) : step))
            wake = wake.addingTimeInterval(day)
        }

        // New sleep evidence may change FUTURE proposals, never a wake target for an opportunity
        // already started. Keep the rolling prefix only for the same itinerary/safety configuration;
        // explicit ticket or sleep-preference edits invalidate `previous` above. Older days remain in
        // the document's bounded history. Future opportunities must not overlap the retained sleep.
        if let previous {
            let started = previous.days.filter {
                $0.wake >= start.addingTimeInterval(-3600) &&
                    $0.wake.addingTimeInterval(-$0.sleepHours * 3600) <= now
            }
            if let last = started.last {
                days = Array((started + days.filter {
                    $0.wake.addingTimeInterval(-$0.sleepHours * 3600) > now &&
                        $0.wake.addingTimeInterval(-$0.sleepHours * 3600) >= last.wake
                }).prefix(45))
            }
        }

        // A gradual wake trajectory describes adjustment, not the local operating day.
        // For a large eastbound jump with a usable final overnight flight, protect
        // destination night and schedule meals locally. Never use this as light evidence.
        var practicalDays = days
        var firstBreakfast: Date?
        var transfer: Span?
        var optionalNap: Span?
        if settings.ageGroup.supportsTimedLight || settings.ageGroup == .teen, let leg = flights.last {
            let arrival = leg.arrival.instant
            let zone = leg.arrival.place.zone
            let offset = zone.secondsFromGMT(for: arrival) - origin.zone.secondsFromGMT(for: arrival)
            let localWake = wallTime(near: arrival, minutes: Double(settings.wakeMinutes), zone: zone)
            let bedtime = localWake.addingTimeInterval(-duration * 3600)
            let usableStart = max(bedtime, leg.departure.instant.addingTimeInterval(3600))
            let usableEnd = min(localWake, arrival.addingTimeInterval(-3600))
            if wrappedMinutes(Double(offset) / 60) >= 480,
               abs(localWake.timeIntervalSince(arrival)) <= 3 * 3600,
               usableEnd.timeIntervalSince(usableStart) >= 3 * 3600, bedtime < finish {
                practicalDays = days.filter { $0.wake <= bedtime.addingTimeInterval(-6 * 3600) }
                // A short evening leg, overnight stop and long daytime leg. Use the
                // requested home wake on departure day. A connection is usable only
                // after clearing the airport buffers, never for the full ticket gap.
                if flights.count == 3, flights[0].elapsed <= 6 * 3600, flights[1].elapsed >= 7 * 3600 {
                    let departure = flights[0].departure.instant
                    var home = Calendar(identifier: .gregorian)
                    home.timeZone = origin.zone
                    let morning = home.date(bySettingHour: settings.wakeMinutes / 60,
                        minute: settings.wakeMinutes % 60, second: 0, of: departure)!
                    let stop = timeline.itinerary.connections[0]
                    let startRest = stop.arrival.instant.addingTimeInterval(5400)
                    let boarding = stop.departure.instant.addingTimeInterval(-5400)
                    let destinationMorning = localWake.addingTimeInterval(-day)
                    let splitEnd = min(boarding, destinationMorning)
                    let splitStart = max(startRest.addingTimeInterval(9 * 3600),
                                         splitEnd.addingTimeInterval(-settings.sleepHours * 3600))
                    let split = splitEnd.timeIntervalSince(splitStart) >= 4 * 3600
                    let endRest = split ? splitEnd : min(boarding, startRest.addingTimeInterval(settings.sleepHours * 3600))
                    let mainStart = split ? splitStart : startRest
                    let homeNight = morning.addingTimeInterval((24 - duration) * 3600)
                    if departure.timeIntervalSince(morning) >= 9 * 3600,
                       startRest >= homeNight.addingTimeInterval(-3 * 3600),
                       startRest <= morning.addingTimeInterval(24 * 3600),
                       endRest.timeIntervalSince(startRest) >= 1800,
                       (6 * 3600...22 * 3600).contains(bedtime.timeIntervalSince(endRest)),
                       morning >= start.addingTimeInterval(-2 * day) {
                        practicalDays.removeAll { $0.wake > morning.addingTimeInterval(-(duration + 6) * 3600) }
                        practicalDays.append(TravelScheduleDay(wake: morning, sleepHours: duration,
                            zoneIdentifier: origin.zone.identifier, shiftMinutes: 0))
                        if split {
                            // Recovery after an overnight arrival, then a separate quiet
                            // opportunity during destination night. Neither implies sleep.
                            practicalDays.append(TravelScheduleDay(wake: startRest.addingTimeInterval(3 * 3600),
                                sleepHours: 3, zoneIdentifier: stop.arrival.place.zone.identifier, shiftMinutes: 0))
                        }
                        transfer = Span(start: mainStart, end: endRest)
                        practicalDays.append(TravelScheduleDay(wake: endRest,
                            sleepHours: endRest.timeIntervalSince(mainStart) / 3600,
                            zoneIdentifier: stop.arrival.place.zone.identifier, shiftMinutes: 0))
                        let nap = morning.addingTimeInterval(9 * 3600)
                        if departure.timeIntervalSince(nap) >= 4 * 3600 {
                            optionalNap = Span(start: nap, end: nap.addingTimeInterval(1200))
                        }
                    }
                }
                var local = Calendar(identifier: .gregorian)
                local.timeZone = zone
                var target = localWake
                while target < finish.addingTimeInterval(day) {
                    if target >= start.addingTimeInterval(-day) {
                        practicalDays.append(TravelScheduleDay(wake: target, sleepHours: duration,
                            zoneIdentifier: zone.identifier, shiftMinutes: 0))
                    }
                    guard let next = local.date(byAdding: .day, value: 1, to: target) else { break }
                    target = next
                }
                firstBreakfast = arrival.addingTimeInterval(5400)
                notes.append("Sleep and meals follow destination time from the last overnight flight. Body-clock adjustment may take longer.")
            }
        }

        // Boarding, landing and short transfers are unavailable, not a promise to sleep through them.
        var blocked = flights.flatMap { [Span(start: $0.departure.instant.addingTimeInterval(-5400),
                                              end: $0.departure.instant.addingTimeInterval(3600)),
                                        Span(start: $0.arrival.instant.addingTimeInterval(-3600),
                                             end: $0.arrival.instant.addingTimeInterval(5400))] }
        blocked += timeline.itinerary.connections.filter { $0.elapsed < 3 * 3600 }.map {
            Span(start: $0.arrival.instant, end: $0.departure.instant)
        }
        var advice: [TravelAdvice] = []
        var sleepSpans: [Span] = []
        for d in practicalDays where settings.ageGroup != .child && settings.ageGroup != .unknown {
            let span = Span(start: d.wake.addingTimeInterval(-d.sleepHours * 3600), end: d.wake)
            for part in subtract(span, blocked: blocked) where part.end.timeIntervalSince(part.start) >= 1800 {
                sleepSpans.append(part)
                let inFlight = flights.contains { $0.departure.instant <= part.start && part.end <= $0.arrival.instant }
                advice.append(TravelAdvice(kind: .sleep,
                                           start: part.start, end: part.end, zoneIdentifier: d.zoneIdentifier,
                                           flightOpportunity: inFlight))
            }
        }
        if let optionalNap {
            sleepSpans.append(optionalNap)
            advice.append(TravelAdvice(kind: .rest, start: optionalNap.start, end: optionalNap.end,
                                       zoneIdentifier: origin.zone.identifier))
        }
        // Missing data remains unknown. Clip fragmented observations to the actual
        // opportunity and count overlapping manual and synced records only once.
        func recordedSeconds(in window: Span) -> TimeInterval? {
            let records = sleeps.filter {
                $0.end <= now && $0.end > window.start && $0.start < window.end
            }
            guard !records.isEmpty else { return nil }
            let gaps = subtract(window, blocked: records.map { Span(start: $0.start, end: $0.end) })
            return window.end.timeIntervalSince(window.start) - gaps.reduce(0.0) {
                $0 + $1.end.timeIntervalSince($1.start)
            }
        }
        func skipped(_ item: TravelAdvice) -> Bool {
            feedback.last { $0.adviceID == item.id && $0.at <= now }?.outcome == .skipped
        }
        if let transfer, let stopSleep = advice.first(where: { $0.kind == .sleep && $0.start == transfer.start }) {
            let missedFirst = advice.contains {
                $0.kind == .sleep && $0.start >= flights[0].arrival.instant &&
                    $0.end <= transfer.start && skipped($0)
            }
            // Optional recovery, not an estimate of physiological sleep need.
            let short = recordedSeconds(in: transfer).map {
                $0 < (missedFirst ? settings.ageGroup.minimumSleepHours : 4) * 3600
            } ?? false
            if skipped(stopSleep) || short {
                let cabin = flights[1]
                let early = cabin.departure.instant.addingTimeInterval(3600)
                let late = min(early.addingTimeInterval(3 * 3600), cabin.arrival.instant.addingTimeInterval(-4 * 3600))
                let manual = timeline.rests.map { Span(start: $0.window.starts.instant, end: $0.window.ends.instant) }
                for part in subtract(Span(start: early, end: late), blocked: sleepSpans + blocked + manual)
                    where part.end.timeIntervalSince(part.start) >= 1800 {
                    sleepSpans.append(part)
                    advice.append(TravelAdvice(kind: .rest, start: part.start, end: part.end,
                        zoneIdentifier: cabin.arrival.place.zone.identifier, flightOpportunity: true))
                    break
                }
            }
        }
        // Offer a future nap on partial evidence. A later sleep update can remove
        // it without waiting for a clock boundary or adding a background timer.
        if transfer != nil, let last = flights.last,
           let sleep = advice.first(where: { $0.kind == .sleep && $0.start >= last.departure.instant && $0.end <= last.arrival.instant }),
           skipped(sleep) || (recordedSeconds(in: Span(start: sleep.start, end: sleep.end))
                .map { $0 < 4 * 3600 } ?? false) {
            let nap = last.arrival.instant.addingTimeInterval(6 * 3600)
            let end = nap.addingTimeInterval(1200)
            if end < finish && !sleepSpans.contains(where: { $0.start < end && nap < $0.end }) {
                sleepSpans.append(Span(start: nap, end: end))
                advice.append(TravelAdvice(kind: .rest, start: nap, end: end, zoneIdentifier: last.arrival.place.zone.identifier))
            }
        }
        for rest in timeline.rests {
            let span = Span(start: rest.window.starts.instant, end: rest.window.ends.instant)
            for part in subtract(span, blocked: blocked + sleepSpans) where part.end.timeIntervalSince(part.start) >= 1200 {
                sleepSpans.append(part)
                advice.append(TravelAdvice(kind: .rest, start: part.start, end: part.end,
                                           zoneIdentifier: rest.window.starts.place.zone.identifier,
                                           flightOpportunity: flights.contains { $0.departure.instant <= part.start && part.end <= $0.arrival.instant }))
            }
        }

        // Reserve up to 30 minutes before each available sleep or manual rest for preparation.
        // Keep meals and light seeking out of the window for dimming screens and cabin lights.
        let unavailable = sleepSpans + blocked
        var preparationSpans: [Span] = []
        for sleep in advice where sleep.kind == .sleep || (sleep.kind == .rest && sleep.end.timeIntervalSince(sleep.start) > 1800) {
            let window = Span(start: sleep.start.addingTimeInterval(-1800), end: sleep.start)
            for part in subtract(window, blocked: unavailable) where part.end.timeIntervalSince(part.start) >= 300 {
                preparationSpans.append(part)
                advice.append(TravelAdvice(kind: .sleepPreparation, start: part.start, end: part.end,
                                           zoneIdentifier: sleep.zoneIdentifier))
            }
        }
        let mealAndLightExclusions = unavailable + preparationSpans
        for (index, d) in practicalDays.enumerated() where settings.ageGroup != .child && settings.ageGroup != .unknown {
            guard index + 1 < practicalDays.count else { continue }
            let next = practicalDays[index + 1]
            let bedtime = next.wake.addingTimeInterval(-next.sleepHours * 3600)
            guard bedtime > d.wake else { continue }
            let waking = Span(start: d.wake, end: bedtime)
            for part in subtract(waking, blocked: unavailable) {
                for kind in [TravelAdvice.Kind.stayAwake, .hydration] {
                    advice.append(TravelAdvice(kind: kind, start: part.start, end: part.end, zoneIdentifier: d.zoneIdentifier))
                }
            }
            let mealCutoff = transfer?.end == d.wake ? flights[2].departure.instant : bedtime.addingTimeInterval(-1800)
            // Meal windows follow the proposed waking day. They never interrupt a planned sleep.
            for (kind, hours) in [(TravelAdvice.Kind.breakfast, 0.5), (.lunch, 5.0), (.dinner, 10.0)] {
                var mealStart = d.wake.addingTimeInterval(hours * 3600)
                if let transfer, d.wake == transfer.end {
                    let flight = flights[1]
                    if kind == .breakfast { mealStart = flight.departure.instant.addingTimeInterval(3600) }
                    if kind == .lunch { mealStart = flight.departure.instant.addingTimeInterval(5 * 3600) }
                    if kind == .dinner {
                        let connection = flight.arrival.instant.addingTimeInterval(5400)
                        mealStart = flights[2].departure.instant.timeIntervalSince(connection) >= 7200
                            ? connection : flight.arrival.instant.addingTimeInterval(-2 * 3600)
                    }
                } else if transfer != nil && kind == .dinner {
                    mealStart = d.wake.addingTimeInterval(11.5 * 3600)
                }
                if kind == .breakfast, let firstBreakfast,
                   abs(firstBreakfast.timeIntervalSince(d.wake)) < 5 * 3600 {
                    mealStart = max(mealStart, firstBreakfast)
                }
                let meal = Span(start: mealStart, end: min(mealStart.addingTimeInterval(3600), mealCutoff))
                guard meal.end > meal.start else { continue }
                for part in subtract(meal, blocked: mealAndLightExclusions) {
                    advice.append(TravelAdvice(kind: kind, start: part.start, end: part.end, zoneIdentifier: d.zoneIdentifier))
                }
            }
        }
        var withheldLargeShift = false
        for d in days where settings.ageGroup != .child && settings.ageGroup != .unknown {
            guard lightEligible, let latest,
                  d.wake <= min(now.addingTimeInterval(48 * 3600), latest.end.addingTimeInterval(48 * 3600)) else { continue }
            // Sleep is a weak proxy after a large clock jump. Fail closed instead of manufacturing
            // a precise PRC crossover for UK–Australia. Eight hours is a conservative product gate.
            let zone = TimeZone(identifier: d.zoneIdentifier)!
            let observedZone = latest.zoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? origin.zone
            let jump = abs(wrappedMinutes(Double(zone.secondsFromGMT(for: d.wake) - observedZone.secondsFromGMT(for: d.wake)) / 60))
            if jump >= 8 * 60 {
                withheldLargeShift = true
                continue
            }
            guard abs(d.shiftMinutes) > 0.01 else { continue }
            // Review literature places Tmin roughly 3–4.5 hours before habitual waking. This is only
            // a scheduling proxy; broad windows stay three hours away from its uncertain crossover.
            let proxy = d.wake.addingTimeInterval(-3.75 * 3600)
            let advance = d.shiftMinutes < 0
            let seek = Span(start: proxy.addingTimeInterval((advance ? 3 : -6) * 3600),
                            end: proxy.addingTimeInterval((advance ? 6 : -3) * 3600))
            let avoid = Span(start: proxy.addingTimeInterval((advance ? -6 : 3) * 3600),
                             end: proxy.addingTimeInterval((advance ? -3 : 6) * 3600))
            for (kind, span) in [(TravelAdvice.Kind.seekLight, seek), (.avoidLight, avoid)] {
                let exclusions = kind == .seekLight ? mealAndLightExclusions : unavailable
                for part in subtract(span, blocked: exclusions) where part.end.timeIntervalSince(part.start) >= 1800 {
                    advice.append(TravelAdvice(kind: kind, start: part.start, end: part.end, zoneIdentifier: d.zoneIdentifier))
                }
            }
        }
        if withheldLargeShift { notes.append("Timed light is withheld for shifts of eight hours or more: sleep alone cannot safely locate the light-response crossover. No rapid adaptation is predicted.") }
        advice = advice.compactMap { item in
            let end = min(item.end, finish)
            guard item.start < end else { return nil }
            return TravelAdvice(kind: item.kind, start: item.start, end: end,
                                zoneIdentifier: item.zoneIdentifier, flightOpportunity: item.flightOpportunity)
        }
        let boundaries = flights.flatMap { [$0.departure.instant, $0.arrival.instant] }.sorted()
        advice = advice.flatMap { item -> [TravelAdvice] in
            let cuts = [item.start] + boundaries.filter { item.start < $0 && $0 < item.end } + [item.end]
            return zip(cuts, cuts.dropFirst()).map { lo, hi in
                let clock = TravelTimelineClock.zone(at: lo, in: timeline)
                return TravelAdvice(kind: item.kind, start: lo, end: hi,
                                    zoneIdentifier: clock.zone.identifier, flightOpportunity: clock.inFlight)
            }
        }
        // Keep past recommendations for continuity only while the itinerary and preferences still match
        // at the controller level. Future advice is always replaced, never appended by notification code.
        var adviceIDs = Set<String>()
        advice = advice.filter { adviceIDs.insert($0.id).inserted }
            .sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
        let plan = TravelPlan(version: 1, inputKey: key, configurationKey: configurationKey, generatedAt: now, validUntil: finish,
                              lastSleepEnd: latest?.end, recordedNights: recent.count,
                              timedLightAvailable: advice.contains { $0.kind == .seekLight },
                              notes: notes, days: days, advice: advice,
                              acknowledgedAdviceIDs: Array(Set(feedback.map(\.adviceID))).sorted())
        try plan.validate()
        return plan
    }

    public static func place(at instant: Date, in timeline: JourneyTimeline) -> Place {
        for flight in timeline.itinerary.flights {
            if instant < flight.arrival.instant { return flight.departure.place }
        }
        return timeline.itinerary.flights.last!.arrival.place
    }

    private static func targetPlace(_ timeline: JourneyTimeline, at instant: Date) -> Place {
        let flights = timeline.itinerary.flights
        for (i, flight) in flights.enumerated() where instant < flight.arrival.instant {
            if instant < flight.departure.instant.addingTimeInterval(-3 * day) { return flight.departure.place }
            var last = i
            while last + 1 < flights.count && flights[last + 1].departure.instant.timeIntervalSince(flights[last].arrival.instant) < day { last += 1 }
            return flights[last].arrival.place
        }
        return flights.last!.arrival.place
    }

    private static func mainSleeps(_ sleeps: [TravelSleep], now: Date, homeZone: String) -> [TravelSleep] {
        var byDay: [String: TravelSleep] = [:]
        for sleep in sleeps where sleep.end <= now && sleep.end >= now.addingTimeInterval(-14 * day) &&
            (3.5...14).contains(sleep.hours) {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: sleep.zoneIdentifier ?? homeZone)!
            let c = cal.dateComponents([.year, .month, .day], from: sleep.end)
            let key = "\(c.year!)-\(c.month!)-\(c.day!)-\(cal.timeZone.identifier)"
            if let old = byDay[key] {
                if (sleep.manual && !old.manual) || (sleep.manual == old.manual && sleep.hours > old.hours) {
                    byDay[key] = sleep
                }
            } else { byDay[key] = sleep }
        }
        var nights: [TravelSleep] = []
        for sleep in byDay.values.sorted(by: { $0.end < $1.end }) {
            if let last = nights.last, sleep.end.timeIntervalSince(last.end) < 18 * 3600 {
                if sleep.manual || (!last.manual && sleep.hours > last.hours) { nights[nights.count - 1] = sleep }
            } else { nights.append(sleep) }
        }
        return nights
    }

    private static func wakeMinute(_ sleep: TravelSleep, zone: String) -> Double {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: sleep.zoneIdentifier ?? zone)!
        return Double(cal.component(.hour, from: sleep.end) * 60 + cal.component(.minute, from: sleep.end))
    }
    private static func wakeCenter(_ sleeps: [TravelSleep], fallbackZone: String) -> Double? {
        let values = sleeps.suffix(7).map { wakeMinute($0, zone: fallbackZone) }
        return values.min { a, b in
            values.reduce(0) { $0 + abs(wrappedMinutes($1 - a)) } < values.reduce(0) { $0 + abs(wrappedMinutes($1 - b)) }
        }
    }
    private static func wakeVariability(_ sleeps: [TravelSleep], center: Double, fallbackZone: String) -> Double {
        sleeps.suffix(7).map { abs(wrappedMinutes(wakeMinute($0, zone: fallbackZone) - center)) }.max() ?? 1440
    }
    private static func wrappedMinutes(_ value: Double) -> Double {
        var result = value.truncatingRemainder(dividingBy: 1440)
        if result > 720 { result -= 1440 }
        if result < -720 { result += 1440 }
        return result
    }
    private static func wallTime(near instant: Date, minutes: Double, zone: TimeZone) -> Date {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = zone
        let start = cal.startOfDay(for: instant)
        let candidates = (-1...1).compactMap { offset -> Date? in
            guard let date = cal.date(byAdding: .day, value: offset, to: start) else { return nil }
            // Generated suggestions can move forward out of a DST gap. Ticket input remains strict.
            return cal.date(bySettingHour: Int(minutes) / 60, minute: Int(minutes) % 60, second: 0,
                            of: date, matchingPolicy: .nextTime, repeatedTimePolicy: .first)
        }
        return candidates.min { abs($0.timeIntervalSince(instant)) < abs($1.timeIntervalSince(instant)) }!
    }
    private static func subtract(_ span: Span, blocked: [Span]) -> [Span] {
        blocked.reduce([span]) { parts, block in
            // Most exclusions belong to other days. Avoid rebuilding the parts array for each.
            guard block.start < span.end && span.start < block.end else { return parts }
            return parts.flatMap { part -> [Span] in
                guard block.start < part.end && part.start < block.end else { return [part] }
                var result: [Span] = []
                if part.start < block.start { result.append(Span(start: part.start, end: block.start)) }
                if block.end < part.end { result.append(Span(start: block.end, end: part.end)) }
                return result
            }
        }
    }
}

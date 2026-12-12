import Foundation
import JetLagPlanner

// Synthetic ticket times, not a live flight service or an efficacy experiment. The app links only
// the library, so no simulated traveler or fixture enters a user's saved plan.
struct Result: Codable {
    let scenario: String
    let age: String
    let deviceZone: String
    let instant: Date
    let adviceCount: Int
    let reminders: Int
    let timedLight: Bool
    let nextStart: Date?
    let nextZone: String?
}
enum SimulationFailure: Error { case violated(String) }
func require(_ valid: Bool, _ message: String) throws {
    if !valid { throw SimulationFailure.violated(message) }
}
func point(_ zone: String, _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) throws -> DatedLocalTime {
    let p = try Place(id: zone, name: zone, zoneIdentifier: zone)
    return DatedLocalTime(instant: try LocalClock(year: year, month: month, day: day, hour: hour, minute: minute).instant(at: p), place: p)
}
func fixture(delay: Int = 0) throws -> JourneyTimeline {
    let flights = [
        try Flight(departure: point("Europe/London", 2026, 12, 25, 20), arrival: point("Asia/Singapore", 2026, 12, 26, 17)),
        try Flight(departure: point("Asia/Singapore", 2026, 12, 26, 21 + delay), arrival: point("Australia/Sydney", 2026, 12, 27, 8 + delay)),
        try Flight(departure: point("Australia/Sydney", 2027, 1, 2, 10), arrival: point("Australia/Adelaide", 2027, 1, 2, 11)),
        try Flight(departure: point("Australia/Adelaide", 2027, 1, 6, 12), arrival: point("Asia/Manila", 2027, 1, 6, 18)),
        try Flight(departure: point("Asia/Manila", 2027, 1, 14, 12), arrival: point("Asia/Singapore", 2027, 1, 14, 15, 45)),
        try Flight(departure: point("Asia/Singapore", 2027, 1, 14, 19), arrival: point("Europe/London", 2027, 1, 15, 1, 30))
    ]
    return try JourneyTimeline(itinerary: Itinerary(flights: flights))
}
func run() throws {
    let base = try point("Europe/London", 2026, 12, 22, 12).instant
    var results: [Result] = []
    for variant in ["normal", "short-sleep", "delayed-flight", "missed-light"] {
        for age in [TravelAgeGroup.unknown, .teen, .adult, .olderAdult] {
            var oracle: [Int: TravelPlan] = [:]
            for deviceZone in ["Europe/London", "Australia/Adelaide", "Asia/Manila"] {
                NSTimeZone.default = TimeZone(identifier: deviceZone)!
                var previous: TravelPlan?
                var observations: [TravelSleep] = []
                var feedback: [TravelFeedback] = []
                for n in -7...34 {
                    let timeline = try fixture(delay: variant == "delayed-flight" && n >= 4 ? 2 : 0)
                    let now = base.addingTimeInterval(Double(n) * 86400)
                    let p = AdaptiveSchedule.place(at: now, in: timeline)
                    var cal = Calendar(identifier: .gregorian); cal.timeZone = p.zone
                    var end = cal.date(bySettingHour: 7, minute: n % 2 == 0 ? 0 : 30, second: 0, of: now)!
                    if end > now { end = cal.date(byAdding: .day, value: -1, to: end)! }
                    let hours: Double = variant == "short-sleep" && n % 4 == 0 ? 5 : 8
                    let start = end.addingTimeInterval(-hours * 3600)
                    if !timeline.itinerary.flights.contains(where: { start < $0.arrival.instant && $0.departure.instant < end }) {
                        observations.append(TravelSleep(start: start, end: end, zoneIdentifier: p.zone.identifier))
                    }
                    guard n >= 0 else { continue }
                    if variant == "missed-light", let old = previous?.advice.first(where: { $0.kind == .seekLight }) {
                        feedback = [TravelFeedback(advice: old, outcome: .skipped, at: now)]
                    }
                    let settings = TravelSettings(ageGroup: age, usesCaffeine: true, cautiousMode: false)
                    let plan = try AdaptiveSchedule.make(timeline: timeline, settings: settings,
                        sleeps: observations, now: now, previous: previous, feedback: feedback)
                    try plan.validate()
                    if let expected = oracle[n] { try require(expected == plan, "Device timezone changed absolute advice") }
                    else { oracle[n] = plan }
                    let repeated = try AdaptiveSchedule.make(timeline: timeline, settings: settings,
                        sleeps: observations, now: now.addingTimeInterval(60), previous: plan, feedback: feedback)
                    try require(plan == repeated, "Non-idempotent reopen")
                    let sleep = plan.advice.filter { $0.kind == .sleep || $0.kind == .rest }
                    let preparation = plan.advice.filter { $0.kind == .sleepPreparation }
                    for advice in plan.advice {
                        try require(!advice.kind.isCaffeine, "Unexpected legacy caffeine guidance")
                        if advice.kind != .sleep && advice.kind != .rest {
                            try require(!sleep.contains { advice.start < $0.end && $0.start < advice.end }, "Conflicting sleep and waking advice")
                        }
                        if [.seekLight, .breakfast, .lunch, .dinner].contains(advice.kind) {
                            try require(!preparation.contains { advice.start < $0.end && $0.start < advice.end }, "Conflicting sleep preparation and light or meal guidance")
                        }
                    }
                    for flight in timeline.itinerary.flights {
                        for rest in sleep {
                            try require(!(rest.start < flight.departure.instant.addingTimeInterval(3600) && flight.departure.instant.addingTimeInterval(-5400) < rest.end), "Sleep during boarding")
                            try require(!(rest.start < flight.arrival.instant.addingTimeInterval(5400) && flight.arrival.instant.addingTimeInterval(-3600) < rest.end), "Sleep during landing")
                        }
                    }
                    let reminders = TravelDelivery.reminders(plan: plan, now: now, otherPendingCount: 50)
                    try require(reminders.count <= 10, "Exceeded available notification slots")
                    let data = try JSONEncoder().encode(TravelWidgetSnapshot(plan: plan, destination: "London", destinationZone: "Europe/London"))
                    let offline = try JSONDecoder().decode(TravelWidgetSnapshot.self, from: data)
                    try require(offline.plan == plan, "Offline snapshot differs")
                    results.append(Result(scenario: variant, age: age.rawValue, deviceZone: deviceZone,
                        instant: now, adviceCount: plan.advice.count, reminders: reminders.count,
                        timedLight: plan.timedLightAvailable, nextStart: plan.next(at: now)?.start,
                        nextZone: plan.next(at: now)?.zoneIdentifier))
                    previous = plan
                }
            }
        }
    }
    struct Report: Codable {
        let description: String
        let checks: Int
        let clinicalEfficacyValidated: Bool
        let results: [Result]
    }
    let report = Report(description: "Synthetic London–Singapore–Sydney–Adelaide–Manila–Singapore–London; four disruption scenarios, four age groups, three device zones, 35 daily recalculations. No network or hardware used.", checks: results.count, clinicalEfficacyValidated: false, results: results)
    let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
    print(String(decoding: try encoder.encode(report), as: UTF8.self))
}
try run()

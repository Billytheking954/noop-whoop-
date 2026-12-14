import Foundation

public enum TravelAgeGroup: String, Codable, CaseIterable, Sendable {
    case unknown, child, teen, adult, olderAdult

    public var minimumSleepHours: Double {
        switch self {
        case .child: return 10
        case .teen, .unknown: return 8
        case .adult, .olderAdult: return 7
        }
    }
    public var supportsTimedLight: Bool { self == .adult || self == .olderAdult }
}

public struct TravelSettings: Codable, Equatable, Sendable {
    public var homeZone: String
    public var wakeMinutes: Int
    public var sleepHours: Double
    public var ageGroup: TravelAgeGroup
    /// Legacy document field; retained for decoding, never enables recommendations.
    public var usesCaffeine: Bool
    public var cautiousMode: Bool
    public var notifications: Bool

    public init(homeZone: String = "Europe/London", wakeMinutes: Int = 420,
                sleepHours: Double = 8, ageGroup: TravelAgeGroup = .unknown,
                usesCaffeine: Bool = false, cautiousMode: Bool = true,
                notifications: Bool = false) {
        self.homeZone = homeZone; self.wakeMinutes = wakeMinutes; self.sleepHours = sleepHours
        self.ageGroup = ageGroup; self.usesCaffeine = usesCaffeine
        self.cautiousMode = cautiousMode; self.notifications = notifications
    }

    public func validate() throws {
        guard TimeZone(identifier: homeZone) != nil, (0..<1440).contains(wakeMinutes),
              sleepHours.isFinite, (ageGroup.minimumSleepHours...12).contains(sleepHours) else {
            throw TravelFailure.invalidSettings
        }
    }
}

public enum TravelFailure: Error, Equatable {
    case invalidSettings, invalidSleep, excessiveJourney, invalidPlan, unsupportedVersion(Int)
}

/// A sleep interval, not a circadian-phase measurement. Unknown recording zones remain explicit.
public struct TravelSleep: Codable, Equatable, Sendable {
    public let start: Date
    public let end: Date
    public let zoneIdentifier: String?
    public let manual: Bool
    public var id: String { "\(Int(start.timeIntervalSince1970))-\(Int(end.timeIntervalSince1970))" }

    public init(start: Date, end: Date, zoneIdentifier: String? = nil, manual: Bool = false) {
        self.start = start; self.end = end; self.zoneIdentifier = zoneIdentifier; self.manual = manual
    }
    public var hours: Double { end.timeIntervalSince(start) / 3600 }
    public func validate() throws {
        guard start.timeIntervalSince1970.isFinite, end.timeIntervalSince1970.isFinite,
              start < end, hours <= 24,
              zoneIdentifier == nil || TimeZone(identifier: zoneIdentifier!) != nil else {
            throw TravelFailure.invalidSleep
        }
    }
}

public struct TravelAdvice: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case sleep, rest, seekLight, avoidLight, caffeine, avoidCaffeine
        case stayAwake, breakfast, lunch, dinner, hydration, sleepPreparation

        public var isCaffeine: Bool { self == .caffeine || self == .avoidCaffeine }
    }
    public let id: String
    public let kind: Kind
    public let start: Date
    public let end: Date
    public let zoneIdentifier: String
    public let flightOpportunity: Bool

    // The action announced as next must win the same tie when its interval starts.
    // Persistent IDs provide stable ordering, but alphabetical order can put hydration first.
    private static let priority: [Kind] = [.sleep, .rest, .sleepPreparation, .seekLight, .avoidLight,
                                           .breakfast, .lunch, .dinner, .stayAwake, .hydration]
    static func higherPriority(_ lhs: TravelAdvice, _ rhs: TravelAdvice) -> Bool {
        (priority.firstIndex(of: lhs.kind) ?? Int.max) < (priority.firstIndex(of: rhs.kind) ?? Int.max)
    }

    static func chronological(_ lhs: TravelAdvice, _ rhs: TravelAdvice) -> Bool {
        if lhs.start != rhs.start { return lhs.start < rhs.start }
        if higherPriority(lhs, rhs) { return true }
        if higherPriority(rhs, lhs) { return false }
        return lhs.id < rhs.id
    }

    public init(kind: Kind, start: Date, end: Date, zoneIdentifier: String, flightOpportunity: Bool = false) {
        // Delivery calendars have whole-second precision. Quantize once, before persistence,
        // so cards, widget transitions and reminders share the same absolute instants.
        let start = Date(timeIntervalSince1970: floor(start.timeIntervalSince1970))
        let end = Date(timeIntervalSince1970: floor(end.timeIntervalSince1970))
        self.kind = kind; self.start = start; self.end = end
        self.zoneIdentifier = zoneIdentifier; self.flightOpportunity = flightOpportunity
        id = "\(kind.rawValue)-\(Int(start.timeIntervalSince1970))-\(Int(end.timeIntervalSince1970))-\(zoneIdentifier)"
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, start, end, zoneIdentifier, flightOpportunity
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        kind = try values.decode(Kind.self, forKey: .kind)
        start = Date(timeIntervalSince1970: floor(try values.decode(Date.self, forKey: .start).timeIntervalSince1970))
        end = Date(timeIntervalSince1970: floor(try values.decode(Date.self, forKey: .end).timeIntervalSince1970))
        zoneIdentifier = try values.decode(String.self, forKey: .zoneIdentifier)
        flightOpportunity = try values.decode(Bool.self, forKey: .flightOpportunity)
        // Retain legacy IDs so saved feedback still refers to the same recommendation.
        id = try values.decode(String.self, forKey: .id)
    }

    public var title: String {
        switch kind {
        case .sleep: return flightOpportunity ? "Sleep in flight" : "Sleep"
        case .rest: return end.timeIntervalSince(start) <= 1800 ? "Optional nap" : "Planned rest"
        case .seekLight: return "Seek light"
        case .avoidLight: return "Avoid bright light"
        case .caffeine: return "Optional usual caffeine"
        case .avoidCaffeine: return "Avoid caffeine"
        case .stayAwake: return flightOpportunity ? "Stay awake if able" : "Stay awake"
        case .breakfast: return "Breakfast"
        case .lunch: return "Lunch"
        case .dinner: return "Dinner"
        case .hydration: return "Drink water regularly"
        case .sleepPreparation: return "Prepare for sleep"
        }
    }
    public var detail: String {
        switch kind {
        case .sleep: return "Dim lights and rest in the dark if safe. Set your own alarm. At airports, check your gate and keep announcements audible. Mark skipped if you miss sleep."
        case .rest: return "Rest if sleepy. Eat if hungry when you wake. Set an alarm and keep announcements audible. Skip this if you feel alert or need to travel to the gate."
        case .seekLight: return "If daylight is available, spend comfortable time outside. This is an approximate sleep-based window, not a light-therapy dose. Never look at the sun."
        case .avoidLight: return "Dim unnecessary light or use an eye mask when safe. Keep enough light for walking, driving and other safety needs."
        case .caffeine: return "Only if you already use it and it is suitable for you. No dose is prescribed. Skip it with sensitivity, pregnancy, medication concerns or clinician advice."
        case .avoidCaffeine: return "Leave at least eight hours before planned sleep. Caffeine can disturb sleep even when you do not notice it."
        case .stayAwake: return flightOpportunity ? "Stay awake if comfortable. If tired, sleep when safe, even on a short flight. Follow crew instructions." : "Keep to your usual activities. Rest somewhere safe if you’re struggling to stay awake. Never drive drowsy."
        case .breakfast: return "Eat breakfast during this window. Follow medical dietary needs and available cabin service."
        case .lunch: return "Eat when food is available. On the ground, take a daylight walk if comfortable."
        case .dinner: return "Eat dinner during this window; finish before sleep preparation. Follow medical dietary needs and cabin service."
        case .hydration: return "Sip water while awake and follow any fluid limits. Flex your ankles and walk every 1–2 hours when safe."
        case .sleepPreparation: return "Dim screens and cabin light. Prepare an eye mask and earplugs; make the space cool and comfortable. Follow crew instructions and keep safety announcements audible."
        }
    }
}

public struct TravelScheduleDay: Codable, Equatable, Sendable {
    public let wake: Date
    public let sleepHours: Double
    public let zoneIdentifier: String
    /// Change to a proposed schedule, not a predicted physiological response.
    public let shiftMinutes: Double
}

public struct TravelPlan: Codable, Equatable, Sendable {
    public let version: Int
    public let inputKey: String
    public let configurationKey: String
    public let generatedAt: Date
    public let validUntil: Date
    public let lastSleepEnd: Date?
    public let recordedNights: Int
    public let timedLightAvailable: Bool
    public let notes: [String]
    public let days: [TravelScheduleDay]
    public let advice: [TravelAdvice]
    public let acknowledgedAdviceIDs: [String]

    public func active(at now: Date) -> [TravelAdvice] {
        guard now < validUntil else { return [] }
        return advice.filter { !$0.kind.isCaffeine && $0.start <= now && now < $0.end && !acknowledgedAdviceIDs.contains($0.id) }
    }
    public func next(at now: Date) -> TravelAdvice? {
        guard now < validUntil else { return nil }
        let upcoming = advice.lazy.filter { $0.start > now && !$0.kind.isCaffeine && !acknowledgedAdviceIDs.contains($0.id) }
        guard let start = upcoming.first?.start else { return nil }
        return upcoming.prefix { $0.start == start }.min(by: TravelAdvice.higherPriority)
    }

    public func validate() throws {
        guard version == 1, generatedAt < validUntil, days.count <= 45, advice.count <= 1000,
              acknowledgedAdviceIDs.count <= 200, generatedAt.timeIntervalSince1970.isFinite,
              validUntil.timeIntervalSince1970.isFinite,
              !days.isEmpty, advice.allSatisfy({
                  $0.start < $0.end && $0.end <= validUntil && $0.start.timeIntervalSince1970.isFinite &&
                  $0.end.timeIntervalSince1970.isFinite && TimeZone(identifier: $0.zoneIdentifier) != nil
              }), days.allSatisfy({
                  $0.wake.timeIntervalSince1970.isFinite && $0.sleepHours.isFinite &&
                  (7...12).contains($0.sleepHours) && $0.shiftMinutes.isFinite &&
                  abs($0.shiftMinutes) <= 60.001 && TimeZone(identifier: $0.zoneIdentifier) != nil
              }), zip(days, days.dropFirst()).allSatisfy({ $0.wake < $1.wake }),
              zip(advice, advice.dropFirst()).allSatisfy({ $0.start <= $1.start }),
              Set(advice.map(\.id)).count == advice.count else { throw TravelFailure.invalidPlan }
    }
}

/// Stable across processes, unlike Swift's randomized Hasher. Not a security primitive.
public enum TravelFingerprint {
    public static func of(_ data: Data) -> String {
        var value: UInt64 = 14695981039346656037
        for byte in data { value = (value ^ UInt64(byte)) &* 1099511628211 }
        return String(value, radix: 16)
    }
}

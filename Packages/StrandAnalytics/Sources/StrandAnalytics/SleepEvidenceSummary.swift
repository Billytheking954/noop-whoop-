import Foundation

/// Accounting for recorded stage intervals, not a new sleep classifier. Gaps and contradictory
/// overlapping labels remain unknown; duplicate rows never add time. This revision is scoped to the Apple implementation.
public struct SleepEvidenceSummary: Sendable {
    public let start: Int
    public let end: Int
    public let intervals: [StageSegment]
    public var windowSeconds: Int { max(0, end - start) }
    public var awakeSeconds: Int { seconds("wake") }
    public var asleepSeconds: Int { seconds("light") + seconds("deep") + seconds("rem") }
    public var unknownSeconds: Int { seconds("unknown") }
    public var classifiedSeconds: Int { awakeSeconds + asleepSeconds }
    public var efficiency: Double? {
        guard windowSeconds > 0, unknownSeconds == 0 else { return nil }
        return Double(asleepSeconds) / Double(windowSeconds)
    }
    public var wakeBouts: [StageSegment] { intervals.filter { $0.stage == "wake" } }

    public func seconds(_ stage: String) -> Int {
        intervals.filter { $0.stage == stage }.reduce(0) { $0 + $1.end - $1.start }
    }

    public init(start: Int, end: Int, stages: [StageSegment]) {
        self.start = start
        self.end = end
        guard end > start else { intervals = []; return }
        var events: [Int: [String: Int]] = [start: [:], end: [:]]
        for segment in stages {
            let lo = max(start, segment.start), hi = min(end, segment.end)
            guard hi > lo else { continue }
            let raw = segment.stage.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let name = SleepStageVocabulary.isWake(raw) ? "wake" : raw
            let stage = ["wake", "light", "deep", "rem"].contains(name) ? name : "unknown"
            events[lo, default: [:]][stage, default: 0] += 1
            events[hi, default: [:]][stage, default: 0] -= 1
        }
        let boundaries = events.keys.sorted()
        var active: [String: Int] = [:]
        var result: [StageSegment] = []
        for i in 0..<(boundaries.count - 1) {
            let lo = boundaries[i], hi = boundaries[i + 1]
            for (name, delta) in events[lo]! { active[name, default: 0] += delta }
            let labels = active.filter { $0.value > 0 }.map(\.key)
            let stage = labels.count == 1 ? labels[0] : "unknown"
            if let last = result.last, last.stage == stage {
                result[result.count - 1].end = hi
            } else {
                result.append(StageSegment(start: lo, end: hi, stage: stage))
            }
        }
        intervals = result
    }
}

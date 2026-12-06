import Foundation

/// Apple consolidation accounting for stored records. This does not classify sensor data.
/// Timed duplicates count once, contradictory labels and missing intervals remain unknown.
/// Untimed totals are preserved only when their block has unambiguous, non-overlapping bounds.
public struct SleepRecordAccounting {
    public struct Block {
        public let start: Int
        public let end: Int
        public let stagesJSON: String?
        public init(start: Int, end: Int, stagesJSON: String?) {
            self.start = start; self.end = end; self.stagesJSON = stagesJSON
        }
    }

    public static let preOnsetStubMaxMin: Double = 240
    public static let preOnsetStubAsleepMaxMin: Double = 3
    public static let preOnsetStubMinorFrac: Double = 0.15
    public static let preOnsetStubMinorAsleepFloorMin: Double = 20

    public static func isPreOnsetAwakeStub(spanMin: Double, asleepMin: Double, refAsleepMin: Double = 0) -> Bool {
        guard spanMin <= preOnsetStubMaxMin else { return false }
        if asleepMin <= preOnsetStubAsleepMaxMin { return true }
        return refAsleepMin > 0 && asleepMin < preOnsetStubMinorFrac * refAsleepMin
            && asleepMin < preOnsetStubMinorAsleepFloorMin
    }

    /// Preserve Sleep's established leading-stub policy for daily and edited-night accounting too.
    /// A genuine first sleep episode (at least 20 minutes) must remain part of a fragmented night.
    public static func nightStart(_ blocks: [Block]) -> Int? {
        let ordered = blocks.sorted { $0.start < $1.start }
        let accounting = ordered.map { block in
            SleepRecordAccounting(start: block.start, end: block.end, blocks: [block])
        }
        let asleep = accounting.map { $0.minutes?.asleep ?? 0 }
        let reference = asleep.max() ?? 0
        for (index, block) in ordered.enumerated() {
            // Missing or contradictory evidence cannot establish a pre-onset awake stub.
            // Keep its bounds so the night's unknown time still withholds efficiency.
            guard accounting[index].efficiency != nil else { return block.start }
            let span = Double(max(0, block.end - block.start)) / 60
            let isStub = isPreOnsetAwakeStub(spanMin: span, asleepMin: asleep[index], refAsleepMin: reference)
            if !isStub { return block.start }
        }
        return ordered.first?.start
    }

    public let windowSeconds: Int
    public let evidence: SleepEvidenceSummary?
    public let minutes: SleepStageTotals.Minutes?
    public let hasUntimedStages: Bool
    private let untimedMinutes: SleepStageTotals.Minutes

    /// Recorded stage coverage includes valid totals-only imports without placing them on a timeline.
    public var classifiedSeconds: Double {
        Double(evidence?.classifiedSeconds ?? 0) + untimedMinutes.inBed * 60
    }

    public var stageCoverage: Double? {
        guard windowSeconds > 0 else { return nil }
        return min(1, classifiedSeconds / Double(windowSeconds))
    }

    public func seconds(_ stage: String) -> Double? {
        guard minutes != nil else { return nil }
        let untimed: Double
        switch stage {
        case "wake": untimed = untimedMinutes.awake
        case "light": untimed = untimedMinutes.light
        case "deep": untimed = untimedMinutes.deep
        case "rem": untimed = untimedMinutes.rem
        default: return nil
        }
        return Double(evidence?.seconds(stage) ?? 0) + untimed * 60
    }

    public var asleepSeconds: Double? {
        guard minutes != nil else { return nil }
        return Double(evidence?.asleepSeconds ?? 0) + untimedMinutes.asleep * 60
    }
    public var unknownSeconds: Int? {
        max(0, Int((Double(windowSeconds) - classifiedSeconds).rounded()))
    }
    public var efficiency: Double? {
        guard let asleepSeconds, windowSeconds > 0,
              abs(Double(windowSeconds) - classifiedSeconds) < 0.000001 else { return nil }
        return min(1, asleepSeconds / Double(windowSeconds))
    }

    public init(start: Int, end: Int, blocks: [Block]) {
        windowSeconds = max(0, end - start)
        var timed: [StageSegment] = []
        var allTimed = !blocks.isEmpty
        var untimed = SleepStageTotals.Minutes()
        for (index, block) in blocks.enumerated() {
            if let data = block.stagesJSON?.data(using: .utf8),
               let decoded = try? JSONDecoder().decode([StageSegment].self, from: data) {
                timed += decoded.compactMap { segment in
                    let lo = max(block.start, segment.start), hi = min(block.end, segment.end)
                    return hi > lo ? StageSegment(start: lo, end: hi, stage: segment.stage) : nil
                }
            } else {
                allTimed = false
                let overlaps = blocks.enumerated().contains { otherIndex, other in
                    otherIndex != index && other.start < block.end && other.end > block.start
                }
                guard !overlaps, block.start >= start, block.end <= end,
                      let data = block.stagesJSON?.data(using: .utf8),
                      (try? JSONSerialization.jsonObject(with: data)) is [String: Any],
                      let totals = SleepStageTotals.minutes(fromStagesJSON: block.stagesJSON),
                      [totals.awake, totals.light, totals.deep, totals.rem].allSatisfy({ $0.isFinite && $0 >= 0 }),
                      totals.inBed * 60 <= Double(max(0, block.end - block.start)) + 0.000001 else { continue }
                untimed.awake += totals.awake; untimed.light += totals.light
                untimed.deep += totals.deep; untimed.rem += totals.rem
            }
        }
        let summary = SleepEvidenceSummary(start: start, end: end, stages: timed)
        evidence = allTimed || summary.classifiedSeconds > 0 ? summary : nil
        untimedMinutes = untimed
        hasUntimedStages = untimed.inBed > 0
        let combined = SleepStageTotals.Minutes(
            awake: Double(summary.awakeSeconds) / 60 + untimed.awake,
            light: Double(summary.seconds("light")) / 60 + untimed.light,
            deep: Double(summary.seconds("deep")) / 60 + untimed.deep,
            rem: Double(summary.seconds("rem")) / 60 + untimed.rem)
        minutes = combined.inBed > 0 ? combined : nil
    }
}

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

    public let windowSeconds: Int
    public let evidence: SleepEvidenceSummary?
    public let minutes: SleepStageTotals.Minutes?
    public let hasUntimedStages: Bool
    public var unknownSeconds: Int? {
        guard let minutes else { return evidence?.unknownSeconds }
        return max(0, windowSeconds - Int((minutes.inBed * 60).rounded()))
    }
    public var efficiency: Double? {
        guard let minutes, windowSeconds > 0, unknownSeconds == 0 else { return nil }
        return minutes.asleep * 60 / Double(windowSeconds)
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
                      (totals.inBed * 60).rounded() <= Double(max(0, block.end - block.start)) else { continue }
                untimed.awake += totals.awake; untimed.light += totals.light
                untimed.deep += totals.deep; untimed.rem += totals.rem
            }
        }
        let summary = SleepEvidenceSummary(start: start, end: end, stages: timed)
        evidence = allTimed || summary.classifiedSeconds > 0 ? summary : nil
        hasUntimedStages = untimed.inBed > 0
        let combined = SleepStageTotals.Minutes(
            awake: Double(summary.awakeSeconds) / 60 + untimed.awake,
            light: Double(summary.seconds("light")) / 60 + untimed.light,
            deep: Double(summary.seconds("deep")) / 60 + untimed.deep,
            rem: Double(summary.seconds("rem")) / 60 + untimed.rem)
        minutes = combined.inBed > 0 ? combined : nil
    }
}

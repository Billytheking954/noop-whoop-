import Foundation
import StrandAnalytics
import StrandDesign
import WhoopStore

/// Immutable selected-night accounting, shared by the iPhone page and its tests.
/// Timestamp-free imports may supply totals, but can never manufacture a timeline or wake bouts.
struct SleepV3Snapshot {
    let night: Night
    let evidence: SleepEvidenceSummary?
    let stages: Stages?
    let blocks: [CachedSleepSession]

    var start: Int { night.session.effectiveStartTs }
    var end: Int { night.session.endTs }
    var windowSeconds: Int { max(0, end - start) }
    var hasSparseMotion: Bool { blocks.contains { $0.stagingSparse == true } }
    var isEdited: Bool { blocks.contains { $0.userEdited } }
    var isNOOPEstimate: Bool { !blocks.isEmpty && blocks.allSatisfy { $0.deviceId?.hasSuffix("-noop") == true } }
    var heartRateSourceIDs: [String] {
        Array(Set(blocks.compactMap { block -> String? in
            guard let id = block.deviceId, !id.isEmpty else { return nil }
            return id.hasSuffix("-noop") ? String(id.dropLast(5)) : id
        })).sorted()
    }

    var asleepSeconds: Double? {
        guard let stages else { return nil }
        return evidence.map { Double($0.asleepSeconds) } ?? stages.asleep * 60
    }

    var unknownSeconds: Int? {
        if let evidence { return evidence.unknownSeconds }
        guard let stages else { return nil }
        return max(0, windowSeconds - Int((stages.total * 60).rounded()))
    }

    init(night: Night) {
        self.night = night
        let starts = night.mainGroupStarts
        blocks = night.sourceBlocks.isEmpty ? [night.session]
            : night.sourceBlocks.filter {
                starts.contains($0.startTs) && $0.endTs > night.session.effectiveStartTs
                    && $0.effectiveStartTs < night.session.endTs
            }
        var segments: [StageSegment] = []
        var allTimed = !blocks.isEmpty
        for block in blocks {
            guard let data = block.stagesJSON?.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode([StageSegment].self, from: data) else {
                allTimed = false
                continue
            }
            // Respect EACH fragment's edited bounds, not only the merged night's start.
            segments += decoded.compactMap { segment in
                let lo = max(block.effectiveStartTs, segment.start)
                let hi = min(block.endTs, segment.end)
                return hi > lo ? StageSegment(start: lo, end: hi, stage: segment.stage) : nil
            }
        }
        let summary = SleepEvidenceSummary(start: night.session.effectiveStartTs,
                                           end: night.session.endTs, stages: segments)
        if allTimed || summary.classifiedSeconds > 0 {
            // A totals-only fragment cannot erase valid timed evidence from another fragment.
            // Do not guess where those untimed totals belong; leave that portion unclassified.
            evidence = summary
            stages = summary.classifiedSeconds > 0 ? Stages(
                awake: Double(summary.awakeSeconds) / 60,
                light: Double(summary.seconds("light")) / 60,
                deep: Double(summary.seconds("deep")) / 60,
                rem: Double(summary.seconds("rem")) / 60) : nil
        } else {
            evidence = nil
            let values = [night.stages.awake, night.stages.light, night.stages.deep, night.stages.rem]
            let span = max(0, night.session.endTs - night.session.effectiveStartTs)
            stages = values.allSatisfy { $0.isFinite && $0 >= 0 }
                && night.stages.total > 0 && (night.stages.total * 60).rounded() <= Double(span)
                ? night.stages : nil
        }
    }

    func seconds(for stage: SleepStage) -> Double? {
        guard let stages else { return nil }
        if let evidence { return Double(evidence.seconds(stage == .awake ? "wake" : stage.rawValue)) }
        switch stage {
        case .awake: return stages.awake * 60
        case .light: return stages.light * 60
        case .deep: return stages.deep * 60
        case .rem: return stages.rem * 60
        }
    }
}

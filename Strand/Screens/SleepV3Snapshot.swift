import Foundation
import StrandAnalytics
import StrandDesign
import WhoopStore

/// Selected-night accounting shared by Sleep, Today-hosted sleep content and the development comparison.
/// Timestamp-free imports may supply totals, but can never manufacture a timeline or wake bouts.
struct SleepNightAnalysis {
    let night: Night
    private let accounting: SleepRecordAccounting
    var evidence: SleepEvidenceSummary? { accounting.evidence }
    var stages: Stages? {
        accounting.minutes.map { Stages(awake: $0.awake, light: $0.light, deep: $0.deep, rem: $0.rem) }
    }
    let blocks: [CachedSleepSession]
    var hasUntimedStages: Bool { accounting.hasUntimedStages }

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

    var asleepSeconds: Double? { accounting.asleepSeconds }
    var stageCoverage: Double? { accounting.stageCoverage }
    var unknownSeconds: Int? { accounting.unknownSeconds }
    var efficiency: Double? { accounting.efficiency }

    var intervals: [SleepInterval] {
        evidence?.intervals.compactMap { interval in
            let stage: SleepStage
            switch interval.stage {
            case "wake": stage = .awake
            case "light": stage = .light
            case "deep": stage = .deep
            case "rem": stage = .rem
            default: return nil
            }
            return SleepInterval(stage: stage, start: TimeInterval(interval.start - start),
                                 end: TimeInterval(interval.end - start))
        } ?? []
    }

    init(night: Night) {
        self.night = night
        let starts = night.mainGroupStarts
        blocks = night.sourceBlocks.isEmpty ? [night.session]
            : night.sourceBlocks.filter {
                starts.contains($0.startTs) && $0.endTs > night.session.effectiveStartTs
                    && $0.effectiveStartTs < night.session.endTs
            }
        accounting = SleepRecordAccounting(start: night.session.effectiveStartTs,
                                               end: night.session.endTs, blocks: blocks.map {
            .init(start: $0.effectiveStartTs, end: $0.endTs, stagesJSON: $0.stagesJSON)
        })
    }

    func seconds(for stage: SleepStage) -> Double? {
        switch stage {
        case .awake: return accounting.seconds("wake")
        case .light: return accounting.seconds("light")
        case .deep: return accounting.seconds("deep")
        case .rem: return accounting.seconds("rem")
        }
    }
}

// Retain the experimental screen and its existing test seam during consolidation.
typealias SleepV3Snapshot = SleepNightAnalysis

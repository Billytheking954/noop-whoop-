import SwiftUI
import StrandDesign

/// Additional evidence beneath the existing stage chart. The chart, navigation and HR remain in Sleep.
struct SleepEvidenceDetails: View {
    let analysis: SleepNightAnalysis

    var body: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                if let unknown = analysis.unknownSeconds, unknown > 0 {
                    row(Text("Unclassified time", tableName: "SleepV3"), duration(Double(unknown)))
                    Text("Unclassified time is excluded from sleep and awake totals.", tableName: "SleepV3")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                        row(Text("Sleep window", tableName: "SleepV3"), duration(Double(analysis.windowSeconds)))
                        if let evidence = analysis.evidence, analysis.windowSeconds > 0 {
                            row(Text("Stage coverage", tableName: "SleepV3"), (Double(evidence.classifiedSeconds) / Double(analysis.windowSeconds))
                                .formatted(.percent.precision(.fractionLength(0))))
                        }
                        row(Text("Detected awake", tableName: "SleepV3"), duration(analysis.seconds(for: .awake)))
                        if let evidence = analysis.evidence, evidence.classifiedSeconds > 0 {
                            row(Text("Detected periods", tableName: "SleepV3"), evidence.wakeBouts.count.formatted())
                            if let longest = evidence.wakeBouts.map({ $0.end - $0.start }).max() {
                                row(Text("Longest detected period", tableName: "SleepV3"), duration(Double(longest)))
                                ForEach(Array(evidence.wakeBouts.enumerated()), id: \.offset) { _, interval in
                                    HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.gap) {
                                        Text("\(Night.clockString(interval.start)) – \(Night.clockString(interval.end))")
                                        Spacer(minLength: NoopMetrics.gap)
                                        Text(duration(Double(interval.end - interval.start)))
                                            .monospacedDigit()
                                    }
                                    .font(StrandFont.caption)
                                    .accessibilityElement(children: .combine)
                                }
                            }
                        } else {
                            Text("Stage timing is unavailable. Totals cannot show when an awakening happened.", tableName: "SleepV3")
                        }
                        if analysis.hasUntimedStages && analysis.evidence != nil {
                            Text("Stage timing is unavailable. Totals cannot show when an awakening happened.", tableName: "SleepV3")
                        }
                        Text("Awake is the time the stored estimate detected, not proof that every awakening was captured.", tableName: "SleepV3")
                    }
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .padding(.top, NoopMetrics.space1)
                } label: {
                    Text("Awake periods", tableName: "SleepV3").font(StrandFont.headline)
                }
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                        if analysis.isNOOPEstimate {
                            Text("NOOP estimate from stored strap data", tableName: "SleepV3")
                        } else {
                            Text("Stored sleep record; source accuracy is not verified", tableName: "SleepV3")
                        }
                        if analysis.isEdited {
                            Text("This sleep window has a saved manual edit.", tableName: "SleepV3")
                        }
                        if analysis.hasSparseMotion {
                            Text("Motion coverage is sparse. Sleep and awake time may be incomplete.", tableName: "SleepV3")
                        }
                        Text("NOOP may miss quiet wakefulness. These stages are not validated to Apple Watch or WHOOP accuracy.", tableName: "SleepV3")
                        Text("Older saved records may contain filled gaps. Original sensor data is needed to verify them.", tableName: "SleepV3")
                    }
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .padding(.top, NoopMetrics.space1)
                } label: {
                    Text("About this estimate", tableName: "SleepV3").font(StrandFont.headline)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ label: Text, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.gap) {
                label
                Spacer(minLength: NoopMetrics.gap)
                Text(value).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                label
                Text(value).monospacedDigit()
            }
        }
        .font(StrandFont.body)
        .accessibilityElement(children: .combine)
    }

    private func duration(_ seconds: Double?) -> String {
        guard let seconds else { return String(localized: "Not available") }
        let minutes = max(0, Int((seconds / 60).rounded()))
        if minutes < 60 { return String(localized: "\(minutes)m") }
        return String(localized: "\(minutes / 60)h \(minutes % 60)m")
    }
}

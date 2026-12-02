import SwiftUI
import Charts
import StrandAnalytics
import StrandDesign
import WhoopStore

/// Separate, read-only iPhone experience. The stored estimate is never silently re-labelled as truth.
struct SleepV3View: View {
    @EnvironmentObject private var repo: Repository
    @Environment(\.dismiss) private var dismiss
    let nights: [Night]
    @State private var selected: Int
    @State private var highlighted: SleepStage?
    @State private var buckets: [HRBucket] = []
    @State private var loadedKey: String?

    init(nights: [Night], initialIndex: Int) {
        self.nights = nights
        _selected = State(initialValue: min(max(0, initialIndex), max(0, nights.count - 1)))
    }

    var body: some View {
        NavigationStack {
            ScreenScaffold(title: nil, lazy: true) {
                if nights.indices.contains(selected) {
                    nightContent(SleepV3Snapshot(night: nights[selected]))
                } else {
                    Text("No sleep data available", tableName: "SleepV3")
                        .font(StrandFont.body)
                }
            }
            .navigationTitle(Text("Sleep v3", tableName: "SleepV3"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func loadKey(_ snapshot: SleepV3Snapshot) -> String {
        "\(repo.deviceId)|\(repo.refreshSeq)|\(snapshot.start)|\(snapshot.end)|\(snapshot.heartRateSourceIDs.joined(separator: ","))"
    }

    private func nightContent(_ snapshot: SleepV3Snapshot) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
            dateNavigation(snapshot)
            overview(snapshot)
            timeline(snapshot)
            stageBreakdown(snapshot)
            wakeDetail(snapshot)
            heartRate(snapshot)
            evidenceNote(snapshot)
        }
        .task(id: loadKey(snapshot)) {
            let key = loadKey(snapshot)
            loadedKey = nil
            let readings = await repo.hrBuckets(deviceIds: snapshot.heartRateSourceIDs,
                                                from: snapshot.start, to: snapshot.end, bucketSeconds: 60)
            guard !Task.isCancelled, key == loadKey(snapshot) else { return }
            buckets = NightHRStats.acceptedBuckets(readings, from: snapshot.start, to: snapshot.end)
            loadedKey = key
        }
    }

    private func dateNavigation(_ snapshot: SleepV3Snapshot) -> some View {
        HStack(spacing: NoopMetrics.gap) {
            Button { selected += 1; highlighted = nil } label: {
                Image(systemName: "chevron.left").frame(minWidth: NoopMetrics.minimumTouchTarget, minHeight: NoopMetrics.minimumTouchTarget)
            }
            .disabled(selected + 1 >= nights.count)
            .accessibilityLabel("Previous night")
            VStack(spacing: NoopMetrics.space1) {
                Text(date(snapshot.end).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .font(StrandFont.headline)
                    .accessibilityAddTraits(.isHeader)
                Text("\(snapshot.night.onsetText) – \(snapshot.night.wakeText)")
                    .font(StrandFont.captionNumber).foregroundStyle(StrandPalette.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
            Button { selected -= 1; highlighted = nil } label: {
                Image(systemName: "chevron.right").frame(minWidth: NoopMetrics.minimumTouchTarget, minHeight: NoopMetrics.minimumTouchTarget)
            }
            .disabled(selected == 0)
            .accessibilityLabel("Next night")
        }
        .foregroundStyle(StrandPalette.textPrimary)
    }

    private func overview(_ snapshot: SleepV3Snapshot) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                Text("Estimated time asleep", tableName: "SleepV3").font(StrandFont.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(duration(snapshot.asleepSeconds))
                    .font(StrandFont.title1).monospacedDigit()
                    .foregroundStyle(StrandPalette.textPrimary)
                Divider()
                valueRow("Detected awake", tableName: "SleepV3", duration(snapshot.seconds(for: .awake)))
                if let unknown = snapshot.unknownSeconds, unknown > 0 {
                    valueRow("Unclassified time", tableName: "SleepV3", duration(Double(unknown)))
                }
                valueRow("Sleep window", tableName: "SleepV3", duration(snapshot.windowSeconds > 0 ? Double(snapshot.windowSeconds) : nil))
                if let evidence = snapshot.evidence, snapshot.windowSeconds > 0 {
                    valueRow("Stage coverage", tableName: "SleepV3", (Double(evidence.classifiedSeconds) / Double(snapshot.windowSeconds))
                        .formatted(.percent.precision(.fractionLength(0))))
                }
                valueRow("Sleep efficiency", tableName: "SleepV3", (snapshot.evidence?.efficiency).map { $0.formatted(.percent.precision(.fractionLength(0))) }
                    ?? String(localized: "Not available"))
                VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                    if (snapshot.unknownSeconds ?? 0) > 0 {
                        Text("Unclassified time is excluded from sleep and awake totals.", tableName: "SleepV3")
                    }
                    if snapshot.hasSparseMotion {
                        Text("Motion coverage is sparse. Sleep and awake time may be incomplete.", tableName: "SleepV3")
                    }
                    Text("Awake is the time the stored estimate detected, not proof that every awakening was captured.", tableName: "SleepV3")
                }
                .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func timeline(_ snapshot: SleepV3Snapshot) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                Text("Night timeline", tableName: "SleepV3").font(StrandFont.headline)
                    .accessibilityAddTraits(.isHeader)
                if let evidence = snapshot.evidence, evidence.classifiedSeconds > 0 {
                    Chart(Array(evidence.intervals.enumerated()), id: \.offset) { _, interval in
                        if let stage = stage(interval.stage) {
                            RectangleMark(
                                xStart: .value("Start", date(interval.start)),
                                xEnd: .value("End", date(interval.end)),
                                y: .value(String(localized: "Stage", table: "SleepV3"), stage.label), height: .ratio(0.65))
                            .foregroundStyle(StrandPalette.sleepStageColor(stage))
                            .opacity(highlighted == nil || highlighted == stage ? 1 : 0.25)
                            .accessibilityLabel(stage.label)
                            .accessibilityValue("\(Night.clockString(interval.start)) – \(Night.clockString(interval.end)), \(duration(Double(interval.end - interval.start)))")
                        }
                    }
                    .chartXScale(domain: date(snapshot.start)...date(max(snapshot.start + 1, snapshot.end)))
                    .chartYScale(domain: [SleepStage.deep, .light, .rem, .awake].map(\.label))
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) { tick in
                            AxisGridLine()
                            AxisValueLabel {
                                if let instant = tick.as(Date.self) {
                                    Text(Night.clockString(Int(instant.timeIntervalSince1970)))
                                }
                            }
                        }
                    }
                    .frame(height: NoopMetrics.chartHeight)
                    if evidence.unknownSeconds > 0 {
                        Text("Blank sections have no usable stage classification.", tableName: "SleepV3")
                            .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                    }
                } else {
                    Text("Stage timing is unavailable. Totals cannot show when an awakening happened.", tableName: "SleepV3")
                        .font(StrandFont.body).foregroundStyle(StrandPalette.textSecondary)
                }
            }
        }
    }

    private func stageBreakdown(_ snapshot: SleepV3Snapshot) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                Text("Stage durations", tableName: "SleepV3").font(StrandFont.headline)
                    .accessibilityAddTraits(.isHeader)
                if snapshot.stages != nil {
                    ForEach([SleepStage.awake, .rem, .light, .deep], id: \.rawValue) { stage in
                        if (snapshot.evidence?.classifiedSeconds ?? 0) > 0 {
                            Button { highlighted = highlighted == stage ? nil : stage } label: {
                                stageRow(stage, snapshot)
                                    .frame(minHeight: NoopMetrics.minimumTouchTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(highlighted == stage ? .isSelected : [])
                        } else {
                            stageRow(stage, snapshot)
                        }
                    }
                    if (snapshot.evidence?.classifiedSeconds ?? 0) > 0 {
                        Text("Bars use the whole sleep window. Tap a stage to highlight it.", tableName: "SleepV3")
                            .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                    } else {
                        Text("Bars use the whole sleep window.", tableName: "SleepV3")
                            .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                    }
                } else {
                    Text("Not available").font(StrandFont.body).foregroundStyle(StrandPalette.textSecondary)
                }
            }
        }
    }

    private func stageRow(_ stage: SleepStage, _ snapshot: SleepV3Snapshot) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space1) {
            valueRowText(Text(stage.label), duration(snapshot.seconds(for: stage)))
            if let seconds = snapshot.seconds(for: stage), snapshot.windowSeconds > 0 {
                ProgressView(value: min(seconds, Double(snapshot.windowSeconds)), total: Double(snapshot.windowSeconds))
                    .tint(StrandPalette.sleepStageColor(stage))
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func wakeDetail(_ snapshot: SleepV3Snapshot) -> some View {
        if let evidence = snapshot.evidence, evidence.classifiedSeconds > 0 {
            NoopCard {
                VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                    Text("Awake periods", tableName: "SleepV3").font(StrandFont.headline)
                        .accessibilityAddTraits(.isHeader)
                    let bouts = evidence.wakeBouts
                    valueRow("Detected periods", tableName: "SleepV3", bouts.count.formatted())
                    if let longest = bouts.map({ $0.end - $0.start }).max() {
                        valueRow("Longest detected period", tableName: "SleepV3", duration(Double(longest)))
                        DisclosureGroup {
                            ForEach(Array(bouts.enumerated()), id: \.offset) { _, interval in
                                valueRowText(
                                    Text("\(Night.clockString(interval.start)) – \(Night.clockString(interval.end))"),
                                    duration(Double(interval.end - interval.start))
                                )
                                .padding(.vertical, NoopMetrics.space1)
                            }
                        } label: {
                            Text("Detected intervals", tableName: "SleepV3")
                        }
                    }
                }
            }
        }
    }

    private func heartRate(_ snapshot: SleepV3Snapshot) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                Text("Overnight heart rate", tableName: "SleepV3").font(StrandFont.headline)
                    .accessibilityAddTraits(.isHeader)
                if loadedKey != loadKey(snapshot) {
                    ProgressView()
                        .accessibilityLabel(Text("Loading heart rate", tableName: "SleepV3"))
                } else if let stats = NightHRStats(buckets.map(\.bpm)) {
                    TrendChart(points: heartRatePoints(), gradient: Gradient(colors: [StrandPalette.metricRose]),
                        valueRange: max(0, stats.minimum - 5)...(stats.maximum + 5), showsArea: false,
                        height: NoopMetrics.chartHeight,
                        valueFormat: { "\(Int($0.rounded())) bpm" },
                        dateFormat: { Night.clockString(Int($0.timeIntervalSince1970)) },
                        workoutTimeAxis: date(snapshot.start)...date(max(snapshot.start + 1, snapshot.end)))
                    valueRow("Average", stats.formatted(stats.mean))
                    valueRow("Range", "\(stats.formatted(stats.minimum)) – \(stats.formatted(stats.maximum))")
                } else {
                    Text("No heart-rate detail for this night").font(StrandFont.body)
                }
                Text("Heart-rate statistics use recorded one-minute averages. They do not confirm sleep or wake.", tableName: "SleepV3")
                    .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
            }
        }
    }

    private func evidenceNote(_ snapshot: SleepV3Snapshot) -> some View {
        NoopCard {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                    if snapshot.isNOOPEstimate {
                        Text("NOOP estimate from stored strap data", tableName: "SleepV3")
                    } else {
                        Text("Stored sleep record; source accuracy is not verified", tableName: "SleepV3")
                    }
                    Text("NOOP may miss quiet wakefulness. These stages are not validated to Apple Watch or WHOOP accuracy.", tableName: "SleepV3")
                    Text("Older saved records may contain filled gaps. Original sensor data is needed to verify them.", tableName: "SleepV3")
                    Text("Reopen this page after syncing to see updated records.", tableName: "SleepV3")
                }
                .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, NoopMetrics.space1)
            } label: {
                VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                    Text("About this estimate", tableName: "SleepV3").font(StrandFont.headline)
                        .accessibilityAddTraits(.isHeader)
                    if snapshot.isEdited {
                        Text("This sleep window has a saved manual edit.", tableName: "SleepV3")
                            .font(StrandFont.footnote).foregroundStyle(StrandPalette.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func heartRatePoints() -> [TrendPoint] {
        var group = 0
        return buckets.enumerated().map { i, bucket in
            if i > 0 && !NightHRStats.areAdjacent(buckets[i - 1].ts, bucket.ts) { group += 1 }
            return TrendPoint(date: date(bucket.ts), value: bucket.bpm, segment: String(group))
        }
    }

    private func valueRow(_ label: LocalizedStringKey, tableName: String? = nil, _ value: String) -> some View {
        valueRowText(Text(label, tableName: tableName), value)
    }

    private func valueRowText(_ label: Text, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                label.font(StrandFont.body).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: NoopMetrics.gap)
                Text(value).font(StrandFont.bodyNumber).fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                label.font(StrandFont.body).foregroundStyle(StrandPalette.textSecondary)
                Text(value).font(StrandFont.bodyNumber)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private func stage(_ name: String) -> SleepStage? { name == "wake" ? .awake : SleepStage(rawValue: name) }
    private func date(_ timestamp: Int) -> Date { Date(timeIntervalSince1970: Double(timestamp)) }
    private func duration(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return String(localized: "Not available") }
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = Int(seconds.rounded()) % 60 == 0 ? [.hour, .minute] : [.hour, .minute, .second]
        return formatter.string(from: seconds.rounded()) ?? String(localized: "Not available")
    }
}

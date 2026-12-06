import SwiftUI
import StrandDesign

/// Equal entry points to measured vitals and the existing on-device daily summary.
struct TodayOverviewCards: View {
    let briefSummary: LocalizedStringKey
    let briefExpanded: Bool
    let toggleBrief: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: NoopMetrics.space3) { entries }
        } else {
            HStack(alignment: .top, spacing: NoopMetrics.space3) { entries }
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var entries: some View {
        NavigationLink(value: TabRoute.health) {
            tile(title: "Health Monitor", symbol: "heart.text.square",
                 summary: "Live vitals, streamed from the strap.", expanded: false)
        }
        .buttonStyle(.plain)
        Button(action: toggleBrief) {
            tile(title: "Daily Brief", symbol: "text.alignleft",
                 summary: briefSummary, expanded: briefExpanded)
        }
        .buttonStyle(.plain)
        .accessibilityHint(briefExpanded ? Text("Collapse") : Text("Expand"))
    }

    private func tile(title: LocalizedStringKey, symbol: String,
                      summary: LocalizedStringKey, expanded: Bool) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                Image(systemName: symbol)
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.accent)
                    .accessibilityHidden(true)
                Text(title).font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(summary).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize || expanded ? nil : 3)
                Spacer(minLength: NoopMetrics.space1)
                Image(systemName: expanded ? "chevron.up" : "chevron.right")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: NoopMetrics.tileHeight,
                   maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
    }
}

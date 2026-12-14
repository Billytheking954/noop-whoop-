import SwiftUI
import WidgetKit
import StrandDesign
import JetLagPlanner

struct TravelWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: TravelWidgetSnapshot?
}

struct TravelWidgetView: View {
    let entry: TravelWidgetEntry
    var familyOverride: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var systemFamily
    private var family: WidgetFamily { familyOverride ?? systemFamily }
    private var advice: TravelAdvice? { entry.snapshot?.primaryAdvice(at: entry.date) }
    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space1) {
            if family != .accessoryRectangular {
                Text(travelText("Jet Lag · Experimental", table: "JetLag"))
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.accent).lineLimit(1).minimumScaleFactor(0.75)
            }
            if let snapshot = entry.snapshot, entry.date < snapshot.plan.validUntil {
                if let advice {
                    HStack(alignment: .top, spacing: NoopMetrics.space3) {
                        recommendation(advice, snapshot: snapshot)
                        if family == .systemMedium, let next = snapshot.followingAdvice(at: entry.date) {
                            Divider()
                            recommendation(next, snapshot: snapshot, showNext: advice.start <= entry.date)
                        }
                    }

                } else {
                    Text(travelText("No timed action now", table: "JetLag")).font(StrandFont.caption)
                }
            } else {
                Text(travelText("Open NOOP to create or refresh your travel plan.", table: "JetLag")).font(StrandFont.caption)
            }
        }
        .containerBackground(StrandPalette.surfaceBase, for: .widget)
        .widgetURL(URL(string: "noop://jetlag"))
    }
    private func recommendation(_ advice: TravelAdvice, snapshot: TravelWidgetSnapshot, showNext: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space1) {
            Text(verbatim: (showNext && advice.start > entry.date ? travelText("Next", table: "JetLag") + " · " : "") + travelActionTitle(advice))
                .font(StrandFont.caption.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
            Text(verbatim: TravelTimelineClock.range(advice))
                .font(StrandFont.caption).monospacedDigit()
                .lineLimit(family == .accessoryRectangular ? 2 : 3).minimumScaleFactor(0.7)
            // A legacy or multi-leg interval may have no known location. Keep its
            // explicit clock range without guessing that it is at the final destination.
            if family != .accessoryRectangular, let context = snapshot.adviceContexts?[advice.id],
               showsTravelContext(context, for: advice) {
                ViewThatFits(in: .vertical) {
                    Text(verbatim: context)
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Color.clear.frame(height: 0)
                }.layoutPriority(-1)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

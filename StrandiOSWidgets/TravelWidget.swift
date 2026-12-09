import SwiftUI
import WidgetKit
import StrandDesign
import JetLagPlanner

struct TravelWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: TravelWidgetSnapshot?
}

struct TravelWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> TravelWidgetEntry { TravelWidgetEntry(date: Date(), snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (TravelWidgetEntry) -> Void) {
        completion(TravelWidgetEntry(date: Date(), snapshot: TravelWidgetStorage.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<TravelWidgetEntry>) -> Void) {
        let now = Date(), snapshot = TravelWidgetStorage.load()
        let dates = [now] + (snapshot?.boundaries(after: now) ?? [])
        completion(Timeline(entries: dates.map { TravelWidgetEntry(date: $0, snapshot: snapshot) }, policy: .atEnd))
    }
}

struct TravelWidgetView: View {
    let entry: TravelWidgetEntry
    @Environment(\.widgetFamily) private var family
    private var advice: TravelAdvice? {
        guard let plan = entry.snapshot?.plan else { return nil }
        let active = plan.active(at: entry.date)
        return active.first { $0.kind == .sleep || $0.kind == .rest } ??
            active.first { $0.kind == .seekLight || $0.kind == .avoidLight } ?? active.first ?? plan.next(at: entry.date)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space1) {
            Text(travelText("Jet Lag · Experimental", table: "JetLag")).font(StrandFont.caption).foregroundStyle(StrandPalette.accent)
            if let snapshot = entry.snapshot, entry.date < snapshot.plan.validUntil {
                if family != .accessoryRectangular {
                    Text(verbatim: advice.map { $0.zoneIdentifier.replacingOccurrences(of: "_", with: " ") } ?? snapshot.destination).font(StrandFont.headline)
                }
                if let advice {
                    Text(verbatim: travelText(advice.title)).font(StrandFont.body).lineLimit(2)
                    Text(verbatim: Self.label(advice.start, zone: advice.zoneIdentifier)).font(StrandFont.caption).lineLimit(2)
                } else { Text(travelText("No timed action now", table: "JetLag")).font(StrandFont.caption) }
                if family != .accessoryRectangular {
                    Text(travelText("Approximate guidance. Open NOOP daily and after changes.", table: "JetLag"))
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                }
            } else {
                Text(travelText("Open NOOP to create or refresh your travel plan.", table: "JetLag")).font(StrandFont.caption)
            }
        }
        .containerBackground(StrandPalette.surfaceBase, for: .widget)
        .widgetURL(URL(string: "noop://jetlag"))
    }
    private static func label(_ date: Date, zone: String) -> String {
        let f = DateFormatter(); f.locale = .autoupdatingCurrent
        f.timeZone = TimeZone(identifier: zone); f.dateFormat = "EEE d MMM HH:mm ZZZZZ"
        return f.string(from: date)
    }
}

struct TravelWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TravelWidgetStorage.kind, provider: TravelWidgetProvider()) { TravelWidgetView(entry: $0) }
            .configurationDisplayName(Text(travelText("Jet Lag", table: "JetLag")))
            .description(Text(travelText("Offline now and next travel guidance. Open NOOP daily to refresh reminders and recorded sleep.", table: "JetLag")))
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

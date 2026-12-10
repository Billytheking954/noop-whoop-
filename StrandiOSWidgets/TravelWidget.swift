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
    private var advice: TravelAdvice? { entry.snapshot?.primaryAdvice(at: entry.date) }
    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space1) {
            if family != .accessoryRectangular {
                Text(travelText("Jet Lag · Experimental", table: "JetLag"))
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.accent).lineLimit(1)
            }
            if let snapshot = entry.snapshot, entry.date < snapshot.plan.validUntil {
                if let advice {
                    Text(verbatim: (advice.start > entry.date ? travelText("Next", table: "JetLag") + " · " : "") + travelText(advice.title))
                        .font(StrandFont.headline).lineLimit(family == .accessoryRectangular ? 1 : 2)
                        .minimumScaleFactor(0.75)
                    Text(verbatim: Self.range(advice))
                        .font(StrandFont.caption).monospacedDigit().lineLimit(2).minimumScaleFactor(0.8)
                    if family != .accessoryRectangular {
                        Text(verbatim: [Self.duration(advice), snapshot.adviceContexts?[advice.id]]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(StrandFont.caption).lineLimit(2)
                        Text(verbatim: advice.zoneIdentifier.replacingOccurrences(of: "_", with: " "))
                            .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary).lineLimit(1)
                    }
                    if family == .systemMedium, let next = snapshot.followingAdvice(at: entry.date) {
                        Divider()
                        Text(travelText("Next", table: "JetLag")).font(StrandFont.caption)
                        Text(verbatim: travelText(next.title) + " · " + Self.range(next))
                            .font(StrandFont.caption).lineLimit(2)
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
    private static func range(_ advice: TravelAdvice) -> String {
        guard let zone = TimeZone(identifier: advice.zoneIdentifier) else { return "—" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let f = DateFormatter(); f.locale = .autoupdatingCurrent; f.timeZone = zone
        // At a date or DST transition, show BOTH dates/offsets rather than collapsing an ambiguous range.
        if calendar.isDate(advice.start, inSameDayAs: advice.end),
           zone.secondsFromGMT(for: advice.start) == zone.secondsFromGMT(for: advice.end) {
            f.dateFormat = "EEE d MMM"
            let day = f.string(from: advice.start)
            f.dateFormat = "HH:mm"
            let start = f.string(from: advice.start), end = f.string(from: advice.end)
            f.dateFormat = "ZZZZZ"
            return day + " · " + start + "–" + end + " " + f.string(from: advice.start)
        }
        f.dateFormat = "d MMM HH:mm ZZZZZ"
        return f.string(from: advice.start) + "–" + f.string(from: advice.end)
    }

    private static func duration(_ advice: TravelAdvice) -> String {
        let f = DateComponentsFormatter()
        let seconds = advice.end.timeIntervalSince(advice.start)
        f.allowedUnits = seconds < 60 ? [.second] : [.hour, .minute]
        f.unitsStyle = .abbreviated
        f.zeroFormattingBehavior = .dropAll
        return f.string(from: advice.end.timeIntervalSince(advice.start)) ?? "—"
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

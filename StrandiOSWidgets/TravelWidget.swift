import SwiftUI
import WidgetKit
import StrandDesign
import JetLagPlanner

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

struct TravelWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TravelWidgetStorage.kind, provider: TravelWidgetProvider()) { TravelWidgetView(entry: $0) }
            .configurationDisplayName(Text(travelText("Jet Lag", table: "JetLag")))
            .description(Text(travelText("Offline now and next travel guidance. Open NOOP daily to refresh reminders and recorded sleep.", table: "JetLag")))
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

import Foundation
import JetLagPlanner

/// A single table for stored-domain advice and both native surfaces. Domain values stay locale-free;
/// localized copy never enters itinerary fingerprints or the health database.
func travelText(_ source: String, table: String = "JetLag") -> String {
    String(localized: String.LocalizationValue(source), table: table)
}

/// Elapsed time, independent of clock changes and the zone used to display the interval.
func travelDuration(_ advice: TravelAdvice) -> String {
    let formatter = DateComponentsFormatter()
    let seconds = advice.end.timeIntervalSince(advice.start)
    formatter.allowedUnits = seconds < 60 ? [.second] : [.hour, .minute]
    formatter.unitsStyle = .abbreviated
    formatter.zeroFormattingBehavior = .dropAll
    return formatter.string(from: seconds) ?? "—"
}

func travelActionTitle(_ advice: TravelAdvice) -> String {
    let title = travelText(advice.title)
    return advice.kind == .sleep || advice.kind == .stayAwake ? title.localizedUppercase : title
}

func showsTravelContext(_ context: String, for advice: TravelAdvice) -> Bool {
    guard let zone = TimeZone(identifier: advice.zoneIdentifier) else { return true }
    return context != TravelTimelineClock.zoneLabel(zone, at: advice.start)
}

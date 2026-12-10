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

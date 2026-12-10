import Foundation

/// A single table for stored-domain advice and both native surfaces. Domain values stay locale-free;
/// localized copy never enters itinerary fingerprints or the health database.
func travelText(_ source: String, table: String = "JetLag") -> String {
    String(localized: String.LocalizationValue(source), table: table)
}

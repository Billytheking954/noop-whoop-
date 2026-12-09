import Foundation

// Display-zone interpretation of recorded instants, not a circadian-phase measurement.
enum CircadianLocalClock {
    static func components(at unix: Int, in zone: TimeZone) -> (hour: Double, day: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second],
                                            from: Date(timeIntervalSince1970: Double(unix)))
        let hour = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60 + Double(parts.second ?? 0) / 3600
        let day = (parts.year ?? 0) * 10000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
        return (hour, day)
    }
}

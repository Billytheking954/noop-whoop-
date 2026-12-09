import Foundation
import JetLagPlanner

enum TravelWidgetStorage {
    static let kind = "NOOPTravelWidget"
    static let key = "noop.jetlag.snapshot.v1"

    static func load() -> TravelWidgetSnapshot? {
        guard let data = UserDefaults(suiteName: WidgetSnapshot.suiteName)?.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(TravelWidgetSnapshot.self, from: data),
              (try? snapshot.plan.validate()) != nil else { return nil }
        return snapshot
    }
}

#if os(iOS)
import Foundation
import UserNotifications
import JetLagPlanner

struct JetLagPendingRequest: Equatable {
    let id: String
    let fire: Date?
}

@MainActor
protocol JetLagNotificationClient {
    func isAuthorized() async -> Bool
    func requestPermission() async throws -> Bool
    func pending() async -> [JetLagPendingRequest]
    func remove(_ ids: [String])
    func add(_ reminder: TravelReminder) async throws
}

@MainActor
final class SystemJetLagNotificationClient: JetLagNotificationClient {
    private let center = UNUserNotificationCenter.current()
    func isAuthorized() async -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional || status == .ephemeral
    }
    func requestPermission() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }
    func pending() async -> [JetLagPendingRequest] {
        await center.pendingNotificationRequests().map {
            JetLagPendingRequest(id: $0.identifier, fire: ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate())
        }
    }
    func remove(_ ids: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }
    func add(_ reminder: TravelReminder) async throws {
        let content = UNMutableNotificationContent()
        content.title = travelText("Jet Lag", table: "JetLag") + " · " + travelActionTitle(reminder.advice)
        content.body = JetLagClock.range(reminder.advice) + ". " + travelText(reminder.advice.detail)
        content.categoryIdentifier = "noop.jetlag"
        content.userInfo = ["url": "noop://jetlag", "adviceID": reminder.advice.id]
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: TravelDelivery.utcComponents(for: reminder.fire), repeats: false)
        try await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
    }
}

/// Called only from the controller's serial operation queue, including cancellation. Does not clear
/// alarms or other app reminders. Scheduling is local; Focus, notification permissions and iOS policy
/// still control delivery. No background task is registered for travel.
@MainActor
enum JetLagNotifications {
    static func reconcile(plan: TravelPlan?, enabled: Bool, now: Date,
                          client: JetLagNotificationClient) async throws -> Int {
        let pending = await client.pending()
        let ours = pending.filter { $0.id.hasPrefix(TravelDelivery.prefix) }
        let authorized = await client.isAuthorized()
        let retained = Dictionary(ours.compactMap { request in request.fire.map { (request.id, $0) } },
                                  uniquingKeysWith: { first, _ in first })
        let desired = enabled && authorized ? plan.map {
            // A lead-time cutoff applies to NEW requests, not a valid request already due.
            // Reopening just before delivery must not cancel it. Match both ID and fire time so
            // changed/acknowledged advice, disabled permission and stale plans still cancel.
            TravelDelivery.reminders(plan: $0, now: now, otherPendingCount: pending.count - ours.count,
                                     retaining: retained)
        } ?? [] : []
        // A legacy lead-time alert can share an ID with its replacement. Cancel
        // stale triggers before any add can fail, even if the ID still exists.
        let obsolete = ours.filter { request in
            !desired.contains { $0.id == request.id && $0.fire == request.fire }
        }
        client.remove(obsolete.map(\.id))
        for reminder in desired {
            if !ours.contains(where: { $0.id == reminder.id && $0.fire == reminder.fire }) {
                try await client.add(reminder)
            }
        }
        return desired.count
    }
}
#endif

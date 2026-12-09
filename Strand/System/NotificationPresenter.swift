import Foundation
import UserNotifications

/// Foreground presentation delegate for the app's local notifications (wind-down nudge, smart-alarm
/// backup, battery/illness alerts).
///
/// Without a `UNUserNotificationCenterDelegate`, iOS/macOS suppress a notification's banner while the
/// app is in the FOREGROUND (the default). A user testing a reminder with the app open would see
/// nothing and conclude notifications are broken. Returning banner + sound + list here makes them
/// visible whether the app is open or not — matching what the user expects from a reminder.
///
/// Cross-platform (iOS + macOS). Register once at launch:
/// `UNUserNotificationCenter.current().delegate = NotificationPresenter.shared`.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {

    static let shared = NotificationPresenter()

    private override init() { super.init() }

    /// K5: wired by the app root (`StrandApp` on macOS, `StrandiOSApp` on iOS) at launch to route a
    /// tapped scheduled morning-brief notification to the Coach screen via `NavRouter.openCoach()`. nil
    /// is a safe no-op (the tap is simply not routed) rather than a crash if this ever fires before the
    /// root has wired it.
    var onCoachBriefTapped: (() -> Void)?
    @MainActor private var jetLagTapPending = false
    @MainActor var onJetLagTapped: (() -> Void)? {
        didSet { deliverPendingJetLagTap() }
    }

    /// Retain a cold-launch tap until the gated native shell has installed its receiver.
    @MainActor func receiveJetLagTap() {
        jetLagTapPending = true
        deliverPendingJetLagTap()
    }

    @MainActor private func deliverPendingJetLagTap() {
        guard jetLagTapPending, let onJetLagTapped else { return }
        jetLagTapPending = false
        onJetLagTapped()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    /// Route the morning brief and experimental travel categories. Alarm, battery and other existing
    /// notifications retain their normal app-opening behavior.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.notification.request.content.categoryIdentifier == CoachBriefScheduler.notificationCategoryId {
            onCoachBriefTapped?()
        }
        if response.notification.request.content.categoryIdentifier == "noop.jetlag" {
            Task { @MainActor in self.receiveJetLagTap() }
        }
        completionHandler()
    }
}

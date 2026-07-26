import Foundation
import UserNotifications

/// Real, `UNUserNotificationCenter`-backed implementation of
/// `DelayNotificationScheduling`. Every operation is best-effort and
/// non-throwing to the caller (rule 5): a denied or undetermined permission,
/// or any system error, silently no-ops rather than propagating — the
/// timer/outcome flow in `CravingState` never depends on this succeeding.
public final class UserNotificationScheduler: DelayNotificationScheduling {
    public init() {}

    /// Requests authorization lazily, only the first time it's needed, and
    /// never blocks the caller on the result.
    public func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// Schedules a local notification keyed by `cravingID` so `cancel` can
    /// find it again. Fires on a time interval derived from `fireDate`
    /// rather than the absolute date, since `UNTimeIntervalNotificationTrigger`
    /// requires a positive interval — `endEarly()`/backgrounding scenarios
    /// where `fireDate` has already passed still schedule (clamped to the
    /// 1-second minimum) rather than throwing.
    public func scheduleCompletion(cravingID: UUID, at fireDate: Date) async {
        let content = UNMutableNotificationContent()
        content.title = "Delay complete"
        content.body = "Check in — how's it going?"
        content.sound = .default

        let interval = max(1, fireDate.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: cravingID.uuidString, content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }

    public func cancel(cravingID: UUID) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [cravingID.uuidString])
        center.removeDeliveredNotifications(withIdentifiers: [cravingID.uuidString])
    }
}

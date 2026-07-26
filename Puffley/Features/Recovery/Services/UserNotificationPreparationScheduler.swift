import Foundation
import UserNotifications

/// Real `UNUserNotificationCenter`-backed pre-arm (recovery-engine contract §0).
///
/// "Pre-arm" is, precisely, a **consented local notification** scheduled for the
/// next occurrence of the user's risk window. It does NOT start a delay or a
/// Live Activity — iOS has no on-device API to auto-start a Live Activity at a
/// future time (push-to-start needs APNs, which Puffley does not use). When the
/// notification fires and the user taps it, the app opens **pre-filled** so the
/// existing delay begins on one deliberate foreground tap. See the app's
/// notification-tap routing for the other half of the flow.
///
/// Every operation is best-effort. `schedule` returns `false` when authorization
/// is denied/undetermined or the add fails, so the caller records the
/// preparation as `.notificationUnavailable` and the always-available manual
/// delay remains the fallback — the flow never dead-ends.
public final class UserNotificationPreparationScheduler: PreparationScheduling {
    /// userInfo keys the app's notification delegate reads to open a pre-filled
    /// delay for the tapped preparation.
    public static let preparationIDKey = "preparationID"
    public static let durationMinutesKey = "durationMinutes"
    /// Notification-identifier prefix so pre-arm reminders are distinguishable
    /// from the craving-completion notifications (which key on craving UUIDs).
    public static let identifierPrefix = "prearm."

    public init() {}

    public func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// Places a one-shot calendar notification at `fireDate`. Returns whether a
    /// reminder was actually scheduled (authorized + added).
    public func schedule(preparationID: UUID, fireDate: Date, durationMinutes: Int) async -> Bool {
        let center = UNUserNotificationCenter.current()

        // Ask once if we've never asked; then honour whatever the user decided.
        await requestAuthorizationIfNeeded()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return false }

        let content = UNMutableNotificationContent()
        // Non-punitive, no assumption of abstinence, no claim anything auto-starts.
        content.title = "Your usual window is coming up"
        content.body = "Want a short delay ready if an urge shows up?"
        content.sound = .default
        content.userInfo = [
            Self.preparationIDKey: preparationID.uuidString,
            Self.durationMinutesKey: durationMinutes,
        ]

        // Calendar trigger (year…minute), non-repeating: fires at that wall-clock
        // time even if the app is closed or the device rebooted. A past/near
        // fireDate simply won't fire — the caller computes the next occurrence.
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let request = UNNotificationRequest(identifier: Self.identifierPrefix + preparationID.uuidString,
                                            content: content, trigger: trigger)
        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }

    public func cancel(preparationID: UUID) async {
        let id = Self.identifierPrefix + preparationID.uuidString
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }
}

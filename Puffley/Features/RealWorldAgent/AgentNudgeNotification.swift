import Foundation
import UserNotifications

/// Deliver a leaving-work nudge as a notification, not only as an in-app sheet.
///
/// The nudge's whole premise is that it arrives *in the world*: the person has just left
/// work, the phone is in their pocket, and the app is not open. Until now the nudge was
/// only a sheet, so it was seen when the app next came to the foreground — which is
/// exactly the moment the person no longer needs it.
///
/// **This does not change what decides.** The proposal has already been through Claude,
/// the validator and `AgentActionPolicy` before this is called; a suppressed nudge never
/// reaches here. This is the delivery of a decision, not a second place decisions get
/// made.
///
/// **It never claims anything started.** The body offers, and the person taps to open a
/// pause they then confirm. The app has no mechanism to begin one on its own, and the
/// copy is written so nobody could infer otherwise.
public enum AgentNudgeNotification {

    /// Ask for notification permission once, and only if never asked.
    ///
    /// Worth calling well before a nudge can fire. Left to `post`, iOS raises the
    /// permission alert at the exact moment the nudge arrives — so the alert covers the
    /// nudge that prompted it, and the person is asked to allow something they cannot yet
    /// see. Asking when the agent is switched on is both calmer and more honest: that is
    /// the moment they are deciding whether Puffley may reach them at all.
    public static func requestAuthorizationIfNeeded(
        center: UNUserNotificationCenter = .current()) async {
        guard await center.notificationSettings().authorizationStatus == .notDetermined
        else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// Fires immediately, carrying Claude's own reason as the body.
    ///
    /// Not silent-on-failure by accident: `false` means the person did not grant
    /// notifications, which is a legitimate choice, and the in-app sheet still exists.
    /// The nudge degrades to where it was rather than to nothing.
    @discardableResult
    public static func post(reason: String,
                            interpretation: String?,
                            center: UNUserNotificationCenter = .current()) async -> Bool {
        // Ask once if never asked, then honour whatever was decided — the same rule
        // `UserNotificationPreparationScheduler` follows. Without the request this
        // returned false forever on a fresh install, which is a nudge that silently
        // never arrives rather than one the person declined.
        //
        // Better still is to have asked *before* now: see `requestAuthorizationIfNeeded`.
        await requestAuthorizationIfNeeded(center: center)
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return false }

        let content = UNMutableNotificationContent()
        content.title = Copy.title
        // Claude's `userFacingReason` verbatim — already length-bounded and
        // denylist-screened by `validateAgentResponse`, so nothing unvetted reaches a
        // lock screen. Rewriting it here would put words in Puffley's mouth that no
        // validator checked.
        content.body = reason
        content.sound = .default
        content.interruptionLevel = .active
        content.userInfo = [Self.nudgeKey: true]
        if let interpretation {
            // Shown when the banner is expanded, so the short body stays scannable and
            // the fuller read is one gesture away rather than absent.
            content.subtitle = interpretation
        }

        // A 1-second trigger rather than nil: an immediate request posted while the app
        // is foregrounded is delivered to the delegate instead of being banner-presented,
        // and the demo needs the banner. One second is below noticing.
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: Self.identifier,
                                            content: content, trigger: trigger)
        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }

    /// Clear a delivered nudge once it has been acted on or dismissed, so a stale banner
    /// cannot offer a pause the app no longer has pending.
    public static func clear(center: UNUserNotificationCenter = .current()) {
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
    }

    static let identifier = "puffley.agent.nudge"
    static let nudgeKey = "puffleyAgentNudge"

    enum Copy {
        /// Names the moment, promises nothing. "You've just left work" would assert a
        /// location the notification cannot see from here; the reason line carries the
        /// specifics Claude actually grounded.
        static let title = "A moment worth pausing for"
    }
}

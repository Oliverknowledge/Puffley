import Foundation
import ActivityKit

/// Thin, best-effort wrapper over ActivityKit for Puffley's Live Activities.
///
/// Shared by the app (starts/updates/ends on the craving + session flows) and
/// the resolve intents (end on outcome). Every call is best-effort: if Live
/// Activities are disabled by the user or unavailable, the methods no-op and
/// the app behaves exactly as it did before this phase — the taper/tracking
/// logic never depends on an activity existing.
///
/// `Activity.request` must run from the app (it is not permitted from the
/// widget-extension process), so these start/update methods are only ever
/// called from app code, never from a Control's intent.
enum LiveActivityController {

    // MARK: - Craving delay

    /// Starts a craving-delay Live Activity if none is already running for this
    /// craving. Returns whether an activity is now live.
    @discardableResult
    static func startCravingDelay(cravingID: UUID, startedAt: Date, minutes: Int) -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return false }
        // Don't double-start for the same craving.
        if Activity<CravingDelayAttributes>.activities
            .contains(where: { $0.attributes.cravingID == cravingID.uuidString }) {
            return true
        }
        let attributes = CravingDelayAttributes(cravingID: cravingID.uuidString,
                                                startedAt: startedAt,
                                                delayMinutes: minutes)
        let content = ActivityContent(state: CravingDelayAttributes.ContentState(),
                                      staleDate: attributes.endsAt)
        do {
            _ = try Activity.request(attributes: attributes, content: content)
            return true
        } catch {
            return false
        }
    }

    /// Ends the craving-delay activity for a specific craving.
    static func endCravingDelay(cravingID: UUID) async {
        for activity in Activity<CravingDelayAttributes>.activities
        where activity.attributes.cravingID == cravingID.uuidString {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Ends any stray craving-delay activities (e.g. one whose craving was
    /// resolved elsewhere). Used on app foreground to reconcile.
    static func endAllCravingDelays() async {
        for activity in Activity<CravingDelayAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    // MARK: - Vaping session

    @discardableResult
    static func startSession(sessionID: UUID, startedAt: Date, puffCount: Int) -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return false }
        if Activity<VapeSessionAttributes>.activities
            .contains(where: { $0.attributes.sessionID == sessionID.uuidString }) {
            return true
        }
        let attributes = VapeSessionAttributes(sessionID: sessionID.uuidString, startedAt: startedAt)
        let content = ActivityContent(state: VapeSessionAttributes.ContentState(puffCount: puffCount),
                                      staleDate: nil)
        do {
            _ = try Activity.request(attributes: attributes, content: content)
            return true
        } catch {
            return false
        }
    }

    static func updateSession(sessionID: UUID, puffCount: Int) async {
        for activity in Activity<VapeSessionAttributes>.activities
        where activity.attributes.sessionID == sessionID.uuidString {
            await activity.update(ActivityContent(state: VapeSessionAttributes.ContentState(puffCount: puffCount),
                                                  staleDate: nil))
        }
    }

    static func endSession(sessionID: UUID) async {
        for activity in Activity<VapeSessionAttributes>.activities
        where activity.attributes.sessionID == sessionID.uuidString {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}

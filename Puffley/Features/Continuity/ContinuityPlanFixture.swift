#if DEBUG
import Foundation

/// A canned Continuity Plan for screenshots and for driving the simulator, where
/// there is no camera to scan a real one.
///
/// DEBUG-only in its entirety. It is emitted as **JSON, then encoded into a real
/// `puffley://plan` code, then imported through `ContinuityPlanImporter`** — the
/// same path a scan takes, including every validation. A fixture that took a
/// shortcut past the decoder would be a screenshot of a feature that doesn't work.
public enum ContinuityPlanFixture {

    /// Import the canned plan at launch: `-importPlanFixture`.
    public static let importArgument = "-importPlanFixture"
    /// Remove whatever is stored, so a demo can start from standalone: `-clearPlan`.
    public static let clearArgument = "-clearPlan"

    /// Dates are relative to `now` so the fixture never rots into an expired plan.
    public static func json(now: Date = Date()) -> Data {
        let issued = ContinuityPlanDates.dateTimeString(now.addingTimeInterval(-3 * 86_400))
        let review = ContinuityPlanDates.dayString(now.addingTimeInterval(28 * 86_400))
        return Data("""
        {
          "schemaVersion": 2,
          "planId": "plan-demo-0001",
          "issuedAt": "\(issued)",
          "clinician": { "displayName": "Dr Chen" },
          "patientFirstName": "Sam",
          "goal": {
            "text": "Cut down to five a day before our next appointment",
            "source": "Let's aim to get you down to about five a day by the time I see you next."
          },
          "triggers": [
            { "text": "The drive home after a late shift",
              "source": "You said the worst one is the drive home after a late shift." },
            { "text": "Standing outside with colleagues at break",
              "source": "And breaks — when everyone else is stood outside, that's a hard one." }
          ],
          "allowedInterventions": [
            { "kind": "delay", "text": "Wait ten minutes before deciding",
              "source": "If you can hold off ten minutes, most of them pass on their own." },
            { "kind": "walk", "text": "Walk to the end of the road and back",
              "source": "A short walk works for you — you told me that last time." }
          ],
          "prohibitedTopics": [
            { "topic": "medication",
              "source": "Anything about the patches or the strength, that comes back to me." }
          ],
          "escalationRules": [
            { "condition": "Three or more hard days in a row",
              "action": "book-appointment",
              "source": "If you get three bad days together, don't wait for the review — book in." }
          ],
          "taper": {
            "currentPerDay": { "value": 15, "source": "I'm on about fifteen a day at the moment." },
            "targetPerDay": { "value": 5, "source": "Let's aim to get you down to about five a day." },
            "weeklyReductionPercent": 10
          },
          "reviewDate": "\(review)",
          "patientSummary": "We agreed on five a day for now, with the drive home and breaks as the two to watch. Ten minutes or a short walk. Anything about your patches comes back to me.",
          "confidence": { "overall": "high", "uncertain": ["Whether breaks means every break or just the afternoon one"] }
        }
        """.utf8)
    }

    /// The fixture as a scannable code — what a real QR would contain. Offered on the
    /// import screen in DEBUG so the paste path can be exercised end to end with no
    /// clinician tool in the room.
    public static func code(now: Date = Date()) -> String {
        ContinuityPlanCode.makeCode(json: json(now: now))
    }

    /// Applied when `DefaultContinuityPlanStore` resolves, so the demo needs no
    /// wiring in the app entry point. `-clearPlan` wins if both are passed: the safe
    /// state is the one with no clinician in it.
    static func applyLaunchArguments(to store: ContinuityPlanStore,
                                     arguments: [String] = ProcessInfo.processInfo.arguments,
                                     now: Date = Date()) {
        if arguments.contains(clearArgument) {
            try? store.removePlan()
            return
        }
        guard arguments.contains(importArgument) else { return }
        ContinuityPlanImporter(store: store)(code: code(now: now), now: now)
    }
}
#endif

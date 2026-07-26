import Foundation

/// The one escalation rule Puffley actually acts on.
///
/// A Continuity Plan can carry several escalation rules, and they are otherwise text on
/// the review screen — Puffley shows them and does nothing with them. This implements
/// exactly one, because it is the one whose condition the app can genuinely evaluate
/// from what it already records:
///
///     "If you have three difficult days in a row" → suggest booking a review
///
/// **Deliberately not a parser.** It does not read the clinician's condition text and
/// try to understand it; it checks whether the plan contains a `bookAppointment` rule at
/// all, and applies this fixed, documented meaning. A condition that says something else
/// entirely still displays, and still does nothing — which is honest, where a parser
/// that half-understood it would be worse than silence.
///
/// **Never a notification.** It suggests, on a screen the person chose to open. Puffley
/// does not interrupt someone's day to tell them they are failing.
public enum EscalationWatch {

    /// How many consecutive difficult days trigger the suggestion. Three is the
    /// clinician's own number in the fixture consultation, and the number this rule is
    /// documented as meaning.
    public static let consecutiveDaysNeeded = 3

    /// Whether to suggest booking a review.
    ///
    /// - Parameters:
    ///   - days: the progress window, oldest → newest.
    ///   - plan: the active plan, or `nil`. With no plan there is no clinician to go
    ///     back to, so nothing is suggested.
    public static func shouldSuggestReview(days: [ProgressDay], plan: ContinuityPlan?) -> Bool {
        guard let plan, plan.escalationRules.contains(where: { $0.action == .bookAppointment })
        else { return false }
        return consecutiveDifficultDays(days) >= consecutiveDaysNeeded
    }

    /// The run of difficult days ending at the most recent logged day.
    ///
    /// A "difficult day" is a day that was logged and came in over target — the existing
    /// `isUnderTarget` concept, inverted. Two rules matter here:
    ///
    /// **A gap breaks the run.** A day with nothing logged is not a good day or a bad
    /// one; it is a day Puffley knows nothing about, and counting it either way would be
    /// inventing data. The run stops there.
    ///
    /// **The run must be current.** Three hard days last month, followed by a good week,
    /// is not a reason to book an appointment now — so the count starts at the newest
    /// logged day and walks backwards.
    public static func consecutiveDifficultDays(_ days: [ProgressDay]) -> Int {
        var run = 0
        for day in days.reversed() {
            guard day.hasAnyEntries else { break }
            guard !day.isUnderTarget else { break }
            run += 1
        }
        return run
    }

    /// The clinician's own words for the condition, when the plan carries them, so the
    /// card quotes them rather than paraphrasing a rule they set.
    public static func condition(in plan: ContinuityPlan?) -> String? {
        plan?.escalationRules.first { $0.action == .bookAppointment }?.condition
    }
}

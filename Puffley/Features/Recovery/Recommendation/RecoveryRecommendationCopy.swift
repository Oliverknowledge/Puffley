import Foundation

/// Deterministic IN-MOMENT language for the craving flow (craving-recommendation
/// contract §3, C1). Owned by the copy layer — NOT Claude — so it is instant,
/// offline, and incapable of fabrication or overclaim. Gated by confidence:
/// personalised claims only at `.established`; generic-but-true otherwise (M4).
/// Every line, across every input, is denylist-safe (`ProhibitedLanguage`): no
/// prediction, no cause/effectiveness claim, no medical language, no shame.
public enum RecommendationCopy {

    /// The recommendation's headline, e.g. "Wait 5 minutes" / "Hold. It passes."
    /// / a Tiny Action's label. Never fabricates a number.
    public static func title(_ r: InterventionRecommendation, tinyActions: [TinyAction]) -> String {
        switch r.kind {
        case .delay(let minutes):
            return "Wait \(minutes) \(pluralized(minutes, "minute"))"
        case .hold:
            return "Hold. It passes."
        case .tinyAction(let id):
            return tinyActions.first { $0.id == id }?.label ?? "Try one small thing"
        }
    }

    /// The one-line reason under the recommendation, gated by confidence (§2).
    /// `.defaulting` → generic-but-true, no personal claim, no number. `.emerging`
    /// → a soft, true qualitative line (may name the window). `.established` → a
    /// personalised claim; any number is EXACTLY `passedCount` of `usedCount`.
    public static func reason(_ r: InterventionRecommendation) -> String {
        switch r.confidence {
        case .defaulting:
            return "A gentle first step, no pressure."
        case .emerging:
            if let label = r.evidence.windowLabel {
                return "Around \(label), this is a calm place to start."
            }
            return "This is a calm place to start."
        case .established:
            let counts = "\(r.evidence.passedCount) of \(r.evidence.usedCount)"
            if let label = r.evidence.windowLabel {
                return "This has held for you around \(label) — \(counts) times."
            }
            return "This has held for you here — \(counts) times."
        }
    }

    /// The clinician's endorsement line, e.g. "Dr Chen asked Puffley to offer this."
    ///
    /// Attribution only — it says who authorised the move, never that the move works.
    /// The clinician's own words are shown beneath it by the view as a quotation, so
    /// this sentence is Puffley's and that one is theirs, and the two never blur.
    public static func continuityEndorsement(_ attribution: ContinuityInterventions.Attribution) -> String {
        "\(attribution.clinician) asked Puffley to offer this."
    }

    /// The escalation headline — a fresh modality after "still craving". Worded
    /// from the alternate kind the engine chose for step 1.
    public static func escalationTitle(_ r: InterventionRecommendation, tinyActions: [TinyAction]) -> String {
        switch r.kind {
        case .delay(let minutes):
            return "Give it \(minutes) more \(pluralized(minutes, "minute"))"
        case .hold:
            return "Try holding instead"
        case .tinyAction(let id):
            if let label = tinyActions.first(where: { $0.id == id })?.label {
                return "Try: \(label)"
            }
            return "Try one small thing"
        }
    }

    /// The compassionate close. `passed == true` → warm, non-inflating; `false`
    /// → AVE-safe (no shame, no question mark); `nil` → neutral calm.
    /// `didEscalate` acknowledges the extra effort.
    public static func closeLine(passed: Bool?, didEscalate: Bool) -> String {
        switch passed {
        case .some(true):
            return didEscalate ? "That took real effort. You gave it space."
                               : "Nicely done. You gave it space."
        case .some(false):
            return didEscalate ? "You stayed with it a long while. One moment doesn't define the day."
                               : "One moment doesn't define the day. You showed up."
        case .none:
            return didEscalate ? "You gave that real effort. Be gentle with yourself."
                               : "That's enough for now. Be gentle with yourself."
        }
    }

    /// A single AVE-interrupting reframe shown after "I vaped". One sentence,
    /// never a question, denylist-safe.
    public static func afterLapseReframe() -> String {
        "One moment isn't the whole story — your next choice is still yours."
    }

    // MARK: - Helpers

    private static func pluralized(_ count: Int, _ singular: String) -> String {
        count == 1 ? singular : singular + "s"
    }
}

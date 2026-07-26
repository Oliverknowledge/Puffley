import Foundation

/// Deterministic, on-device keyword → trigger classifier (craving-understanding
/// contract §10). The fail-closed path when Claude is unavailable / consent is off:
/// it produces a structured trigger for storage and generic reflection, entirely
/// on-device.
///
/// Confidence is CAPPED at `.medium`: coarse keyword matching must never reach the
/// `.high` bar that lets the Engine refine the move (contract §3/§5). Move
/// refinement therefore requires Claude's higher-quality understanding — remove
/// Claude and the move-refinement disappears, by design.
public enum OnDeviceTriggerClassifier {

    /// Ordered so the most specific/precise categories win on overlap (e.g. "party"
    /// while "drinking" → alcohol; "worst day" → emotional before generic stress).
    private static let ordered: [(CravingTrigger, [String])] = [
        (.alcohol, ["drinking", "drink", "drunk", "tipsy", "beer", "wine", "pub", "bar", "alcohol", "hungover"]),
        (.emotional, ["worst day", "broke up", "break up", "breakup", "lonely", "alone", "sad", "cried",
                      "crying", "upset", "anxious", "anxiety", "panic", "grief", "heartbroken",
                      "already failed", "gave in", "no point", "don't care", "do not care", "hate myself",
                      "worthless", "hopeless"]),
        (.social, ["friends", "everyone", "they're vaping", "they are vaping", "peer", "people around",
                   "mates", "colleagues are", "offered me"]),
        (.celebration, ["celebrat", "birthday", "won", "winning", "promotion", "party", "night out", "toast"]),
        (.work, ["work", "meeting", "deadline", "boss", "shift", "job", "email", "overtime"]),
        (.boredom, ["bored", "boring", "nothing to do", "restless", "idle", "killing time"]),
        (.stress, ["stress", "stressed", "overwhelmed", "overwhelm", "pressure", "too much", "burnt out",
                   "burned out", "frazzled"]),
        (.habit, ["always", "usual", "routine", "every time", "after i eat", "after eating", "with coffee",
                  "automatic", "reflex", "out of habit"]),
    ]

    /// Classify `text`. Returns `(.unknown, .low)` when nothing matches; a keyword
    /// hit yields `(trigger, .medium)` — never `.high`.
    public static func classify(_ text: String) -> (trigger: CravingTrigger, confidence: TriggerConfidence) {
        let lower = text.lowercased()
        guard !lower.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return (.unknown, .low) }
        for (trigger, keywords) in ordered where keywords.contains(where: { lower.contains($0) }) {
            return (trigger, .medium)
        }
        return (.unknown, .low)
    }
}

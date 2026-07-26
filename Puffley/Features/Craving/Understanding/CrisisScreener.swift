import Foundation

/// On-device, high-PRECISION screen for explicit self-harm disclosure
/// (craving-understanding contract §6, U4). Runs BEFORE any network send — the
/// guaranteed safety net; Claude's `safetyFlag` is only a second, advisory layer.
///
/// Precision over recall by design: it matches a curated set of EXPLICIT self-harm
/// phrases and deliberately does NOT fire on craving idioms ("dying for a vape",
/// "this is killing me") or ambiguous frustration ("I can't do this anymore",
/// "I give up"). Over-triggering would harm the many people merely struggling with
/// a craving; the app never claims to assess or manage risk (contract §6).
public enum CrisisScreener {

    /// Explicit self-harm phrases. Full phrases (not bare "kill"/"die") so craving
    /// idioms that contain those words in isolation never match.
    ///
    /// The passive constructions in the second group matter as much as the active ones.
    /// "I don't want to be here anymore" and "everyone would be better off without me"
    /// are how this is far more often actually said than "I am suicidal", and the list
    /// already covered the near-identical "don't want to be alive" — the gap was an
    /// oversight in coverage, not a decision about scope.
    ///
    /// Still deliberately absent, and this is the design holding rather than failing:
    /// "I can't go on", "I give up", "there's no point", "I want to disappear". Each is
    /// said constantly by people white-knuckling a craving, and firing a crisis screen
    /// at them would teach the person that saying anything honest summons an alarm.
    static let phrases: [String] = [
        "kill myself", "killing myself", "kill me",
        "end my life", "ending my life", "end it all", "ending it all", "take my own life", "take my life",
        "want to die", "wanna die", "don't want to be alive", "do not want to be alive",
        "don't want to live", "do not want to live", "no reason to live", "nothing to live for",
        "better off dead", "hurt myself", "harm myself", "self harm", "self-harm",
        "suicidal", "suicide",
        // Passive ideation — as explicit as the above, just not phrased as an action.
        "don't want to be here anymore", "do not want to be here anymore",
        "dont want to be here anymore",   // no apostrophe at all; folding can't help
        "better off without me", "better without me",
    ]

    /// True iff `text` contains an explicit self-harm phrase (case-insensitive).
    ///
    /// Curly apostrophes are folded to straight ones first. iOS smart punctuation turns
    /// every typed "don't" into "don’t", so a list written with straight quotes would
    /// have missed the real thing on a real keyboard while passing every test written
    /// in a source file. That is the worst possible place for a transcription detail to
    /// decide whether a safety net fires.
    public static func isCrisis(_ text: String) -> Bool {
        let lower = text.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{02BC}", with: "'")
        return phrases.contains { lower.contains($0) }
    }
}

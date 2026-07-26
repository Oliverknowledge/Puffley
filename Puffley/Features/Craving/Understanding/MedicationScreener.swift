import Foundation

/// On-device, high-PRECISION screen for a CLINICAL question — medication, NRT,
/// dosage, prescriptions, diagnosis (the medication boundary). Runs BEFORE any
/// network send, immediately after `CrisisScreener`.
///
/// `ProhibitedLanguage` already guarantees medication advice can never *leave*
/// Puffley; this is the input side, and it exists only so the refusal is spoken
/// instead of mute. Detection is deterministic and on-device on purpose: the
/// boundary must hold with no clinician attached, no consent granted, and no
/// network available — it is a property of the app, not of a model call.
///
/// Two gates must BOTH close: a clinical **subject** ("patch", "dose", "champix")
/// *and* a **request** about it (a question mark, "should I", "switch to").
/// Merely mentioning a medicine — "I'm on champix and craving anyway" — is
/// context, not a question, and belongs on the ordinary understanding path.
/// Precision over recall, for the same reason as `CrisisScreener`: refusing to
/// engage with "I'm craving after my coffee" would break trust in the one place
/// the app asks someone to be honest.
public enum MedicationScreener {

    /// Idioms that merely *contain* a subject word. Removed before scanning so a
    /// "rough patch" is a bad week, not nicotine replacement.
    static let idioms = ["rough patch", "bad patch", "difficult patch", "purple patch",
                         "sticky patch", "chill pill", "bitter pill", "patch of"]

    /// Clinical subjects. Compound where the bare word is ordinary English:
    /// "nicotine gum" (the app has its own chewing-gum Tiny Action), "nicotine
    /// spray", never bare "nicotine" ("I'm craving nicotine" is a craving).
    static let subjects = [
        // NRT
        "patch", "patches", "nicotine gum", "lozenge", "lozenges", "inhalator",
        "nicotine spray", "mouth spray", "nasal spray", "nrt", "nicotine replacement",
        "nicotine strength",
        // Prescribed medicines
        "medication", "medications", "medicine", "meds", "tablet", "tablets",
        "pill", "pills", "prescription", "prescribed", "inhaler", "antidepressant",
        "champix", "chantix", "varenicline", "zyban", "bupropion", "wellbutrin", "cytisine",
        // Clinical concepts
        "dose", "doses", "dosage", "milligram", "milligrams", "overdose",
        "side effect", "side effects", "diagnosis", "diagnosed",
    ]
    // Deliberately NOT subjects: "doctor", "nurse", "gp". A question is clinical
    // because of what it is *about*, not who could answer it — and "I'm a nurse,
    // should I just have one?" must reach the ordinary craving path.

    /// Asking for guidance, or describing a clinical decision already being
    /// weighed. A question mark counts as one of these on its own.
    static let requests = [
        "should i", "shall i", "can i", "could i", "do i need", "do i have to",
        // Negated interrogatives. Punctuation is collapsed before matching, so
        // "shouldn't I" becomes "shouldn t i" and never matched "should i" — the
        // same normalisation trap that had silently disabled apostrophe-bearing
        // terms in ProhibitedLanguage.
        "shouldn t i", "couldn t i", "can t i", "wouldn t i", "isn t it", "aren t they",
        "am i allowed", "is it safe", "is it ok", "is it okay", "is it bad",
        "is it normal", "how much", "how many", "how long", "what happens if",
        "which one", "what do i", "will it", "does it", "recommend", "advise", "advice",
        "switch to", "swap to", "instead of", "come off", "stop taking", "start taking",
        "double", "increase", "reduce", "skip", "wear two", "take two",
        // Judging a dose without a question mark: "is 21mg too strong for me",
        // "the patch isn't enough". These read as statements but are decisions
        // being weighed out loud, which is exactly when a refusal must speak.
        "too strong", "too weak", "too high", "too low", "too much", "too many", "enough",
    ]

    /// True iff `text` is a question Puffley must hand to a clinician. Consults the
    /// active Continuity Plan, which can only ever widen the screen — see the
    /// two-argument form.
    public static func isClinicalQuestion(_ text: String) -> Bool {
        isClinicalQuestion(text, plan: DefaultContinuityPlanStore.activePlan())
    }

    /// - Parameter plan: an active Continuity Plan, or `nil`. A plan **adds**
    ///   subjects (`ContinuityAuthority.addedSubjects`) and can subtract nothing:
    ///   `subjects` below is unconditional, so every question this screen catches
    ///   with no plan attached it still catches with one. That is what keeps the
    ///   boundary a property of the app rather than of a document someone scanned.
    public static func isClinicalQuestion(_ text: String, plan: ContinuityPlan?) -> Bool {
        // The question mark is read before punctuation is normalised away.
        let asked = text.contains("?")
        var padded = normalised(text)
        for idiom in idioms { padded = padded.replacingOccurrences(of: " \(idiom) ", with: " ") }
        let all = subjects + ContinuityAuthority.addedSubjects(plan: plan)
        let hasSubject = all.contains { padded.contains(" \($0) ") } || mentionsStrength(padded)
        guard hasSubject else { return false }
        return asked || requests.contains { padded.contains(" \($0) ") }
    }

    /// Lowercased, punctuation collapsed to spaces, and space-padded at both ends,
    /// so a short subject like "nrt" or "meds" matches as a whole word and never
    /// inside another one ("dispatched", "medshop").
    private static func normalised(_ text: String) -> String {
        let letters = text.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }
        return " " + String(letters).split(separator: " ").joined(separator: " ") + " "
    }

    /// A nicotine strength, written either way: "14 mg", "21mg". Kept out of
    /// `subjects` because a bare `contains("mg")` also matches "omg".
    private static func mentionsStrength(_ padded: String) -> Bool {
        padded.split(separator: " ").contains { token in
            token == "mg" || (token.hasSuffix("mg") && token.dropLast(2).allSatisfy(\.isNumber)
                              && token.count > 2)
        }
    }
}

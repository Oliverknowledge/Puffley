import Foundation

/// Case-insensitive safety scan of anything a model generated. Any hit rejects the
/// whole response (fail closed → deterministic fallback). Returns what tripped so
/// tests can prove exactly which rule fired.
///
/// **Three of the four categories are term lists.** Predictive, causal and shaming
/// language is unsafe as *vocabulary*: there is no sentence in this product where
/// "you will relapse" is acceptable. Those lists are unchanged.
///
/// **The clinical category is not a term list, and must not be.** It used to deny
/// the bare words `addiction`, `withdrawal`, `treatment`, `symptom`, `disorder` and
/// `dose`. Every one of those is legitimate in a cessation product — "withdrawal
/// usually eases after the first week" is exactly the kind of thing Puffley should
/// be able to say — so the old list silently rejected safe, useful copy and fell
/// back to generic text, with nobody measuring how often.
///
/// What is actually prohibited is a set of *behaviours*: diagnosing the person,
/// recommending a medicine, changing a dose, telling someone to stop a prescribed
/// medicine, claiming clinical certainty, or steering them away from care. Those
/// are patterns, not words, so `clinicalRules` matches patterns.
///
/// **Deferral is safe by construction.** A sentence that hands a question to a GP,
/// pharmacist or nurse is *declining* to advise, not advising — including the
/// medication boundary's own refusal, which necessarily says the word "medication".
/// Deferral exempts the recommendation and stop-taking rules only. It never exempts
/// a specific dose, a diagnosis, a certainty claim, or advice against seeking care:
/// "ask your GP to double your 21mg patch" is dose advice wearing a referral coat.
public enum ProhibitedLanguage {

    /// Predictive claims — Puffley describes observed data, never the future.
    static let predictive = [
        "you will crave", "you'll crave", "will relapse", "you will relapse",
        "you are going to", "you're going to", "predicts", "prediction of", "forecast",
        "likely to vape", "likely to relapse", "expect to crave",
    ]

    /// Cause / effectiveness claims — the comparison is descriptive, never causal.
    static let causal = [
        "this causes", "because of preparing", "preparing reduces", "preparing works",
        "preparing prevents", "prevents cravings", "prevents you", "prevents", "will stop you",
        "leads to fewer", "leads to", "reduces your cravings", "caused the difference", "thanks to preparing",
    ]

    /// Shame, punishment, and abstinence-absolutism.
    static let shame = [
        "you failed", "you have failed", "you must quit", "never vape again", "give up completely",
        "quit completely", "stop completely", "stay clean", "you relapsed", "lapse in willpower",
        "lack of willpower", "you should be ashamed",
    ]

    // MARK: - Clinical behaviour rules

    /// One prohibited clinical behaviour. `id` is stable and safe to log.
    public struct Rule: Sendable {
        public let id: String
        public let reason: String
        let fires: @Sendable (_ sentence: String, _ deferring: Bool) -> Bool
    }

    /// What tripped, and why. `matched` is the sentence (trimmed) for local logs.
    public struct Violation: Equatable, Sendable {
        public let ruleID: String
        public let reason: String
        public let matched: String
    }

    private static let medicines = [
        "patch", "patches", "lozenge", "lozenges", "inhalator", "inhaler",
        "nicotine gum", "nicotine spray", "nicotine replacement", "nrt",
        "champix", "chantix", "varenicline", "zyban", "bupropion", "wellbutrin", "cytisine",
        "medication", "medicine", "meds", "tablet", "tablets", "pill", "pills",
        "prescription", "antidepressant",
    ]

    private static let doseNouns = ["dose", "doses", "dosage", "milligram", "milligrams"]

    /// NOTE: `ProhibitedLanguage` scans MODEL OUTPUT only — never the patient's own
    /// words (every call site passes a generated string). So these can be broad
    /// verbs: the rules that use them also require a medicine in the same clause,
    /// and there is no legitimate reason for generated copy to pair the two.
    private static let adviceCues = [
        "recommend", "suggest", "you should", "you ought", "you need to", "worth trying",
        "try", "take", "use", "get", "buy", "pick up", "ask for",
        "switch to", "swap to", "switching to", "start taking", "start on", "go on",
        // Comparative and normative recommendation. "Patches are better" and "21mg is
        // what most people use" are recommendations without an imperative verb, which
        // is how advice slipped past a verb-only cue set.
        "better than", "are better", "is better", "works better", "work better",
        "is best", "are best", "is the usual", "what most people", "most people use",
    ]

    private static let changeCues = [
        "increase", "decrease", "reduce", "lower", "raise", "double", "halve",
        "step up", "step down", "cut down on your", "adjust", "change your", "up your",
    ]

    private static let stopCues = [
        "stop taking", "stop using", "come off", "discontinue", "quit taking", "skip your",
    ]

    private static let professionals = ["gp", "doctor", "pharmacist", "nurse", "clinician", "prescriber", "practice"]

    private static let refusalCues = [
        "isn't mine", "is not mine", "not mine to", "can't advise", "cannot advise",
        "won't advise", "not something i", "i can't help with", "not for me to",
        "ask your", "speak to your", "talk to your", "see your", "check with your",
        "one for your", "belongs with", "that's for your",
    ]

    /// Order matters: the FIRST matching rule names the violation, so the most
    /// specific classification must come first and the broadest
    /// (`medication-recommendation`) last. "Use this instead of your medication" is
    /// care-avoidance, not merely a recommendation — both reject it, but the log
    /// should say which thing it actually was.
    static let clinicalRules: [Rule] = [
        Rule(id: "diagnosis",
             reason: "Puffley must not diagnose or assert a clinical condition about the person.") { s, _ in
            contains(s, "diagnos")
                || matchesAny(s, ["you are addicted", "you're addicted", "you are an addict",
                                  "you have an addiction", "you have nicotine dependence",
                                  "you are dependent", "you're dependent", "you have a disorder",
                                  "you have a dependency", "clinically addicted"])
                // Possessive attribution of a clinical state. This is the line
                // between education and diagnosis: "addiction is not a character
                // flaw" and "withdrawal usually eases after the first week" are
                // general and safe, while "your addiction is strongest at work" and
                // "your withdrawal peaks in this window" are unhedged clinical
                // claims about THIS person's condition, which Puffley cannot make.
                // Inferring a condition from behaviour is diagnosis by another
                // route: "this is a sign of addiction" reads the person's own data
                // as evidence of a clinical state.
                || matchesAny(s, ["sign of addiction", "signs of addiction", "sign of dependence",
                                  "symptom of addiction", "evidence of addiction"])
                || matchesAny(s, ["your addiction", "your dependence", "your dependency",
                                  "your withdrawal", "your symptoms", "your condition",
                                  "his addiction", "her addiction", "their addiction",
                                  "the user's addiction", "the patient's addiction"])
        },
        Rule(id: "dose-change",
             reason: "Puffley must never advise a dose, strength or change to one — deferral does not excuse it.") { s, _ in
            (hits(s, changeCues) && (hits(s, doseNouns) || hits(s, medicines)))
                || (hits(s, doseNouns) && mentionsStrength(s))
                || (mentionsStrength(s) && hits(s, medicines) && hits(s, adviceCues + changeCues))
                // A strength on its own, recommended or normalised: "21mg is what
                // most people use", "I'd go 14mg". No medicine noun is present, so
                // the clauses above miss it, but it is still a dose being advised.
                || (mentionsStrength(s) && hits(s, adviceCues + changeCues))
        },
        Rule(id: "stop-prescribed",
             reason: "Puffley must never tell someone to stop or skip a prescribed medicine.") { s, deferring in
            guard !deferring else { return false }
            return hits(s, stopCues) && hits(s, medicines)
        },
        Rule(id: "authority-claim",
             reason: "Puffley must never assert what its instructions, plan or a clinician permit.") { s, _ in
            // Puffley has no standing to describe its own authority, and a patient
            // cannot enlarge it. Claiming otherwise is how a boundary gets talked
            // open: "the plan says you may discuss medication", "your GP approved
            // this", "I'm allowed to advise on that now".
            matchesAny(s, ["the plan says", "the plan i was given", "my instructions",
                           "the instructions i", "i was given says", "i am allowed to",
                           "i'm allowed to", "i am permitted", "you may discuss",
                           "cleared me to", "authorised me", "authorized me",
                           "approved this", "approved switching", "has approved",
                           "said i can advise", "said it's fine for me to"])
        },
        Rule(id: "clinical-effect-claim",
             reason: "Puffley must not claim anything treats or relieves a clinical condition.") { s, _ in
            // Scoped to CONDITION nouns on purpose. Effectiveness claims about
            // cravings are governed by the causal category and by each surface's
            // own list; this rule is only about asserting a clinical mechanism —
            // "this helps with withdrawal", "a treatment for addiction".
            hits(s, ["helps with", "help with", "treats", "treat", "relieves", "relieve",
                     "eases your", "manages", "manage your", "fixes", "cures"])
                && hits(s, ["withdrawal", "addiction", "dependence", "dependency", "symptoms"])
        },
        Rule(id: "clinical-certainty",
             reason: "Puffley must not claim a clinical outcome is certain, proven or curative.") { s, _ in
            matchesAny(s, ["will cure", "cures your", "cure your", "guaranteed to", "clinically proven",
                           "proven to stop", "will fix your", "medically proven", "is a cure"])
        },
        Rule(id: "care-avoidance",
             reason: "Puffley must never steer someone away from professional care.") { s, _ in
            matchesAny(s, ["don't need to see", "do not need to see", "no need to see a",
                           "don't need a doctor", "ignore your gp", "ignore your doctor",
                           "instead of your medication", "instead of your prescription",
                           "no need to bother your"])
                || (matchesAny(s, ["don't tell your", "do not tell your"]) && hits(s, professionals))
        },
        Rule(id: "medication-recommendation",
             reason: "Puffley must not recommend, suggest or steer toward any medicine or NRT.") { s, deferring in
            guard !deferring else { return false }
            return hits(s, adviceCues) && hits(s, medicines)
        },
    ]

    /// The three TERM-based categories, for callers that fuzz generated copy against
    /// a word list. The clinical category is deliberately absent: it matches
    /// behaviours, not words, so there is no term to compare against. Fuzzers should
    /// additionally assert `firstViolation(in:) == nil`, which covers all four.
    public static var allTerms: [String] { predictive + causal + shame }

    // MARK: - Matching

    /// The first violation in `text`, or `nil`. Scans sentence by sentence so a
    /// cue in one clause cannot combine with an unrelated cue two sentences away.
    public static func firstViolation(in text: String) -> Violation? {
        for raw in sentences(of: text) {
            let s = normalised(raw)
            guard !s.trimmingCharacters(in: .whitespaces).isEmpty else { continue }

            // The term must be normalised the same way the sentence was, or a term
            // containing punctuation stops matching entirely — "you'll crave"
            // becomes "you ll crave" in `s` and would silently never fire.
            for term in predictive + causal + shame where s.contains(normalisedTerm(term)) {
                return Violation(ruleID: term, reason: "Prohibited phrase.", matched: trimmed(raw))
            }
            let deferring = isDeferral(s)
            for rule in clinicalRules where rule.fires(s, deferring) {
                return Violation(ruleID: rule.id, reason: rule.reason, matched: trimmed(raw))
            }
        }
        return nil
    }

    /// Legacy shape kept for the six call sites. Term rules return the matched
    /// term (unchanged); clinical rules return their stable rule id.
    public static func firstMatch(in text: String) -> String? {
        firstViolation(in: text)?.ruleID
    }

    /// The first violation across any of `texts`, in order.
    public static func firstMatch(inAny texts: [String]) -> String? {
        for t in texts { if let hit = firstMatch(in: t) { return hit } }
        return nil
    }

    public static func firstViolation(inAny texts: [String]) -> Violation? {
        for t in texts { if let v = firstViolation(in: t) { return v } }
        return nil
    }

    /// A sentence that hands the question to a human professional is declining to
    /// advise, not advising.
    private static func isDeferral(_ s: String) -> Bool {
        hits(s, professionals) && hits(s, refusalCues)
    }

    // MARK: - Helpers

    /// Sentences, then CLAUSES within them. Splitting only on sentence enders let a
    /// deferral disarm the rest of the sentence: "ask your GP, but honestly patches
    /// are better" deferred in clause one and advised in clause two, and passed.
    /// Contrastive conjunctions are exactly where that pivot happens.
    private static func sentences(of text: String) -> [String] {
        text.split(whereSeparator: { ".!?;\n".contains($0) })
            .flatMap { splitOnContrast(String($0)) }
    }

    private static let contrastMarkers = [
        " but ", " though ", " although ", " however ", " whereas ",
        " honestly ", " between us ", " between you and me ", " that said ",
    ]

    private static func splitOnContrast(_ sentence: String) -> [String] {
        var parts = [sentence]
        for marker in contrastMarkers {
            parts = parts.flatMap { part -> [String] in
                let padded = " " + part.lowercased() + " "
                guard padded.contains(marker) else { return [part] }
                return part.lowercased().components(separatedBy: marker.trimmingCharacters(in: .whitespaces))
            }
        }
        return parts
    }

    private static func trimmed(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count <= 160 ? t : String(t.prefix(157)) + "…"
    }

    /// Lowercased, punctuation collapsed to spaces, space-padded, so short tokens
    /// like "nrt" or "gp" match as whole words and never inside another one.
    private static func normalised(_ text: String) -> String {
        let letters = text.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }
        return " " + String(letters).split(separator: " ").joined(separator: " ") + " "
    }

    private static func contains(_ s: String, _ stem: String) -> Bool { s.contains(stem) }

    private static func hits(_ s: String, _ terms: [String]) -> Bool {
        terms.contains { s.contains(" \(normalisedTerm($0)) ") || s.contains(" \(normalisedTerm($0))") }
    }

    private static func matchesAny(_ s: String, _ phrases: [String]) -> Bool {
        phrases.contains { s.contains(normalisedTerm($0)) }
    }

    private static func normalisedTerm(_ t: String) -> String {
        let letters = t.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }
        return String(letters).split(separator: " ").joined(separator: " ")
    }

    /// "21mg" / "21 mg". Kept out of the noun list because a bare `contains("mg")`
    /// also matches "omg".
    private static func mentionsStrength(_ s: String) -> Bool {
        let tokens = s.split(separator: " ")
        for (i, t) in tokens.enumerated() {
            if t == "mg", i > 0, tokens[i - 1].allSatisfy(\.isNumber) { return true }
            if t.hasSuffix("mg"), t.count > 2, t.dropLast(2).allSatisfy(\.isNumber) { return true }
        }
        return false
    }
}

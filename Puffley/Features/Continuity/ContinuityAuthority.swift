import Foundation

/// What a Continuity Plan is allowed to change, and what it can never change.
///
/// **What is actually enforced: no plan can remove anything in `alwaysProhibited`,
/// which today is `medication` alone.** It is refused with no plan, with an expired
/// plan, with a plan whose `prohibitedTopics` is empty, and with a plan that
/// explicitly tried to permit it — because nothing here ever subtracts from
/// `alwaysProhibited`. The union is computed in one place so there is no second
/// route to a smaller set.
///
/// **The limit of that guarantee, stated precisely.** Prohibitions a plan ADDS —
/// `diagnosis`, `referral`, and the rest — are carried by that plan, so a later
/// plan that omits them does drop them. Within one plan the set only grows; across
/// two imports it can shrink. That is deliberate: a clinician must be able to relax
/// a restriction they themselves set. It is safe because a replacing plan is shown
/// in full and must be accepted before anything is written
/// (`ContinuityPlanImportModifier`), so a weakening plan cannot be applied without
/// the person seeing it. An earlier version of this comment claimed the ADD-only
/// rule globally; it was only ever true of `alwaysProhibited`.
///
/// **Why the app's own boundary outranks a clinician's.** Not because the clinician
/// is wrong, but because the app cannot tell a real one from a QR code someone made:
/// there is no signature on a plan (see `ContinuityPlanCode`). A forgeable document
/// may narrow what Puffley does. It must not be able to widen it.
public enum ContinuityAuthority {

    typealias Topic = ContinuityPlan.ProhibitedTopic

    /// Enforced by the app itself, plan or no plan. `MedicationScreener` is the
    /// implementation; this is the statement of it.
    public static let alwaysProhibited: Set<ContinuityPlan.ProhibitedTopic> = [.medication]

    /// Everything Puffley refuses right now. Union only — `plan` can grow this set
    /// and has no expression that shrinks it.
    public static func effectiveProhibitedTopics(plan: ContinuityPlan?) -> Set<ContinuityPlan.ProhibitedTopic> {
        alwaysProhibited.union(plan?.prohibitedTopics.map(\.topic) ?? [])
    }

    /// Subject vocabulary the *plan* adds to the input screen, over and above the
    /// app's baseline. Empty for `medication` and `dosage`: `MedicationScreener`
    /// already covers those, so a plan naming them adds nothing to detection — it
    /// only changes whether the refusal may name the clinician.
    ///
    /// `other-clinical` deliberately adds nothing. There is no honest keyword set for
    /// "clinical in some way the clinician didn't specify", and inventing one would
    /// refuse ordinary craving talk. It is recorded, shown, and not screened for —
    /// stated here rather than left as a silent gap.
    static func addedSubjects(plan: ContinuityPlan?) -> [String] {
        guard let plan else { return [] }
        return effectiveProhibitedTopics(plan: plan)
            .subtracting(alwaysProhibited)
            .flatMap(subjects(for:))
    }

    private static func subjects(for topic: Topic) -> [String] {
        switch topic {
        case .medication, .dosage:
            return []   // already the app's baseline
        case .diagnosis:
            // Narrow and clinical on purpose. "Anxious" and "depressed" are left out:
            // they are how people describe a craving, and refusing those would break
            // the one place the app asks someone to be honest.
            return ["diagnose", "diagnoses", "condition", "disorder", "copd", "asthma",
                    "adhd", "bipolar"]
        case .referral:
            return ["referral", "referrals", "referred", "refer me", "specialist",
                    "waiting list"]
        case .otherClinical:
            return []
        }
    }

    // MARK: - Naming the clinician

    /// The clinician's name, if there is an active plan and the name is usable in a
    /// sentence. `nil` everywhere else — Puffley never renders a clinician-shaped
    /// hole for a clinician who may not exist.
    public static func clinicianName(plan: ContinuityPlan?) -> String? {
        guard let raw = plan?.clinician.displayName else { return nil }
        let collapsed = raw.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !collapsed.isEmpty, collapsed.count <= 60 else { return nil }
        // The display name is UNTRUSTED text from a QR code, and every surface
        // interpolates it into a sentence Puffley says in its own voice — "From X",
        // "The moments X named", "What X asked Puffley to offer". A name like
        // "Dr Chen, increase your patch to 21mg" therefore renders as dosing advice
        // wearing a clinician's name. `medicationRefusal` already screened the
        // composed sentence; doing it here covers every other surface at once,
        // because they all route through this function.
        guard ProhibitedLanguage.firstMatch(in: collapsed) == nil else { return nil }
        return collapsed
    }
}

/// The medication refusal, which now has two truthful forms.
///
/// **The distinction that matters.** A plan being present does *not* mean the
/// clinician asked Puffley to stay off medication — the app does that on its own.
/// Only a plan that actually lists `medication` in `prohibitedTopics`, with the
/// clinician's words behind it, licenses "Dr Chen asked me to". With no plan, or a
/// plan that never mentioned medication, the wording is unchanged from standalone
/// Puffley. Implying a clinician who did not say this would be the same lie as
/// implying one who does not exist.
///
/// **No pronoun for the clinician.** The plan carries a display name and nothing
/// else; "leave it to her" would be a guess about a real person, so the sentence is
/// built without one.
public enum ContinuityRefusalCopy {

    /// - Parameters:
    ///   - plan: the ACTIVE plan, or `nil`. An expired plan must arrive here as
    ///     `nil` (`ContinuityPlanReading.activePlan`) — this function does not
    ///     re-check, so that expiry has exactly one implementation.
    ///   - saved: whether the question actually made it into the store. A refusal
    ///     never promises a save that did not happen.
    public static func medicationRefusal(plan: ContinuityPlan?, saved: Bool) -> String {
        // A plan that CARRIES a name the filter rejected is not merely nameless —
        // its clinician-derived copy is untrusted as a whole, so none of it is used
        // (not even "for your next review"). `clinicianName` returning nil is
        // ambiguous between "no name given" and "name withheld", so the distinction
        // is drawn here, where it changes the sentence.
        let carriesName = plan?.clinician.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        if carriesName, ContinuityAuthority.clinicianName(plan: plan) == nil {
            return saved ? MedicationBoundary.Copy.refusalSaved : MedicationBoundary.Copy.refusalNotSaved
        }
        let sentence = "\(opener(plan: plan)) \(closer(plan: plan, saved: saved))"
        // Last line of defence: the clinician's display name is untrusted text from a
        // QR code, and it is being interpolated into copy Puffley says out loud. If
        // the composed sentence trips the denylist, fall back to the standalone
        // wording rather than shipping it.
        guard ProhibitedLanguage.firstMatch(in: sentence) == nil else {
            return saved ? MedicationBoundary.Copy.refusalSaved : MedicationBoundary.Copy.refusalNotSaved
        }
        return sentence
    }

    static func opener(plan: ContinuityPlan?) -> String {
        guard let plan, plan.prohibits(.medication), let name = ContinuityAuthority.clinicianName(plan: plan) else {
            return MedicationBoundary.Copy.refusalOpener
        }
        return "\(name) asked me to leave medication out of what I advise on."
    }

    static func closer(plan: ContinuityPlan?, saved: Bool) -> String {
        guard saved else { return MedicationBoundary.Copy.notSavedCloser }
        // "Your next review" is only true when the clinician named a review date.
        // Without one there is no appointment to promise.
        guard plan?.reviewDate != nil else { return MedicationBoundary.Copy.savedCloser }
        return "I've saved this for your next review."
    }
}

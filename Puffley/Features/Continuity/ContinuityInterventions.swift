import Foundation

/// Where a clinician's Continuity Plan meets the craving flow.
///
/// This is the one place a plan changes what Puffley *does* rather than what it
/// says. Everything else about a plan is display; this narrows the move Puffley
/// leads with to something the clinician actually authorised.
///
/// ## The direction of the rule
///
/// A plan may only ever **subtract**. `ContinuityAuthority` states this for
/// prohibitions; the same rule governs interventions, for the same reason — a plan
/// is a QR code with no signature on it (`ContinuityPlanCode`), so a forged one must
/// not be able to make Puffley do something it otherwise would not.
///
/// Concretely, this type never invents a kind. It takes the kinds the engine and the
/// person's own Settings already offer, and answers one question: *which of these did
/// the clinician name?* A plan naming a walk when the person disabled walks in
/// Settings yields nothing — the person's own choices are not overridden by a
/// document, and an intervention the clinician did not name is never promoted.
///
/// ## Why `delay` carries no minutes
///
/// The schema's `kind` is a modality (`delay`, `walk`, …), not a dose. A clinician
/// saying "hold off ten minutes" produces `kind: "delay"` with those words preserved
/// in `source`, but the *number* is not a validated field, and reading one out of
/// free text would be Puffley inventing a clinical quantity. So a `delay` match
/// endorses the modality and leaves the length to the engine, which already picks it
/// from the person's own history.
public enum ContinuityInterventions {

    /// The plan-endorsed kind to lead with, or `nil` when the plan endorses nothing
    /// that is currently on offer.
    ///
    /// - Parameters:
    ///   - plan: the ACTIVE plan, or `nil`. An expired plan must arrive here as `nil`
    ///     — expiry has exactly one implementation (`ContinuityPlanReading.activePlan`).
    ///   - offered: every kind the flow would offer anyway (the engine's own
    ///     recommendation plus the person's enabled options). Nothing outside this
    ///     list can be returned.
    ///
    /// Ordering follows `offered`, so the caller's own preference order — not the
    /// clinician's list order — decides between two endorsed kinds. That keeps the
    /// engine's evidence ranking in charge of *which*, with the plan acting only as a
    /// filter.
    public static func endorsedKind(plan: ContinuityPlan?,
                                    offered: [InterventionKind]) -> InterventionKind? {
        guard let plan else { return nil }
        let kinds = endorsedKinds(plan: plan)
        guard !kinds.isEmpty else { return nil }
        return offered.first { matches($0, endorsed: kinds) }
    }

    /// The clinician's own words behind an endorsed kind, for attribution.
    ///
    /// Returns `nil` unless there is a usable clinician name AND the quote is safe to
    /// render. Both are required: the sentence this feeds names a real person, so it
    /// is built from a validated name and a screened quote or not at all.
    public static func attribution(plan: ContinuityPlan?,
                                   kind: InterventionKind) -> Attribution? {
        guard let plan,
              let clinician = ContinuityAuthority.clinicianName(plan: plan) else { return nil }
        let endorsed = plan.allowedInterventions.filter { intervention in
            guard let planKind = intervention.kind else { return false }
            return matches(kind, endorsed: [planKind])
        }
        // The clinician's `text` is what they authorised; `source` is what they said.
        // Both are untrusted QR text interpolated into Puffley's own voice, so both
        // are screened — an injected instruction must not reach the screen just
        // because it arrived inside a plan.
        guard let intervention = endorsed.first(where: { safe($0.text) && safe($0.source) }) else {
            return nil
        }
        return Attribution(clinician: clinician, text: intervention.text, source: intervention.source)
    }

    /// A clinician-authored endorsement of one move, ready for the copy layer.
    public struct Attribution: Equatable, Sendable {
        /// The validated clinician display name.
        public let clinician: String
        /// What the clinician authorised, in the plan's own words.
        public let text: String
        /// The clinician's verbatim sentence behind it.
        public let source: String

        public init(clinician: String, text: String, source: String) {
            self.clinician = clinician
            self.text = text
            self.source = source
        }
    }

    // MARK: - Matching

    /// The plan's endorsed modalities. `other` is deliberately dropped: it names no
    /// modality, so it can endorse nothing specific, and treating it as a wildcard
    /// would let a vague plan silently endorse everything.
    private static func endorsedKinds(plan: ContinuityPlan) -> [ContinuityPlan.Intervention.Kind] {
        plan.allowedInterventions.compactMap(\.kind).filter { $0 != .other }
    }

    /// Whether an offered kind is one of the endorsed modalities.
    ///
    /// The mapping is deliberately conservative and total — every schema kind is
    /// listed, so adding one to the schema breaks this switch rather than silently
    /// matching nothing.
    private static func matches(_ kind: InterventionKind,
                                endorsed: [ContinuityPlan.Intervention.Kind]) -> Bool {
        endorsed.contains { planKind in
            switch planKind {
            case .delay:
                // The timed pause and the untimed hold are both "create space", which
                // is what a clinician means by holding off.
                return kind.isPrimary
            case .walk:
                return kind == .tinyAction(id: "walk")
            case .water:
                return kind == .tinyAction(id: "water")
            case .breathing:
                // No Tiny Action ships for breathing; the untimed hold is the flow's
                // breathing-shaped move (`BreathingPacer` runs inside it).
                return kind == .hold
            case .reflect:
                return kind == .tinyAction(id: "stretch")
            case .other:
                return false
            }
        }
    }

    private static func safe(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 200 else { return false }
        return ProhibitedLanguage.firstMatch(in: trimmed) == nil
    }
}

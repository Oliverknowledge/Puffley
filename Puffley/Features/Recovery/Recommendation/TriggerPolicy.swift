import Foundation

/// Deterministic trigger → move refinement (craving-understanding contract §5).
/// The ONLY place a Claude-derived trigger may influence the intervention — and it
/// is the ENGINE that applies it, not Claude. Consulted solely at `.high` trigger
/// confidence (U3); selects only from the Engine's already-sanctioned moves; never
/// invents one. Pure and total: returns `base` unchanged for every case not
/// explicitly refined.
public extension RecoveryEngine {

    static func applyTriggerPolicy(base: InterventionRecommendation,
                                   trigger: CravingTrigger,
                                   triggerConfidence: TriggerConfidence,
                                   tinyActions: [TinyAction]) -> InterventionRecommendation {
        // U3: only high-confidence understanding may refine the move.
        guard triggerConfidence == .high else { return base }

        switch trigger {
        case .social, .alcohol, .boredom:
            // A different modality — something to do with the space / a reason to
            // move — tends to fit these contexts better than a silent pause. Only
            // when a Tiny Action actually exists; else leave the base move.
            guard let first = tinyActions.first else { return base }
            // `.defaulting`: this is a words-driven nudge, NOT a per-user evidence
            // claim, so the copy layer must stay generic and never overclaim.
            return InterventionRecommendation(kind: .tinyAction(id: first.id),
                                              confidence: .defaulting, evidence: .none)

        case .stress, .emotional, .celebration, .work, .habit, .unknown:
            // The pause/hold the Engine already chose is appropriate here; the value
            // is the reflection, not a different move.
            return base
        }
    }
}

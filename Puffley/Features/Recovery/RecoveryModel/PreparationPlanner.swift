import Foundation

/// Where Preparation consumes the shared recovery model. The engine still computes
/// a craving-log risk window; but when the closed loop has learned a place-specific
/// high-risk context (from real-world episodes), that context — being more
/// specific and outcome-grounded — takes precedence for the pre-arm, and carries a
/// "This plan changed because…" reason with the exact supporting evidence IDs.
///
/// Deterministic and pure; the Recovery Engine stays the scheduling authority (it
/// just now has a better window to schedule against).
public struct PreparationPlan: Equatable, Sendable {
    public enum Source: String, Sendable { case engine, sharedModel }
    /// The window Preparation should actually pre-arm against.
    public let effectiveWindow: RiskWindow?
    /// "This plan changed because…", when the shared model changed the window.
    public let changeReason: String?
    /// The episode/evidence IDs behind a shared-model change (for provenance).
    public let evidenceIDs: [String]
    public let source: Source
}

public enum PreparationPlanner {
    /// A shared high-risk context needs at least medium confidence to override the
    /// engine's window — below that, the craving-log window stands.
    public static let minimumConfidence: RecoveryConfidence = .medium

    public static func plan(insight: RecoveryInsight, sharedContext: HighRiskContext?) -> PreparationPlan {
        if let ctx = sharedContext, ctx.confidence >= minimumConfidence {
            let window = RiskWindow(startHour: ctx.startHour, endHour: ctx.endHour,
                                    eventCount: ctx.supportingEvidenceIDs.count,
                                    distinctDays: ctx.supportingEvidenceIDs.count,
                                    runnerUpCount: 0)
            let place = ctx.placeLabel.isEmpty ? "that moment" : ctx.placeLabel
            let reason = "This plan changed because leaving \(place) has preceded your cravings — Puffley now pre-arms your pause for that window."
            return PreparationPlan(effectiveWindow: window, changeReason: reason,
                                   evidenceIDs: ctx.supportingEvidenceIDs, source: .sharedModel)
        }
        // No shared learning strong enough → the engine's window is unchanged.
        return PreparationPlan(effectiveWindow: insight.riskWindow, changeReason: nil,
                               evidenceIDs: [], source: .engine)
    }
}

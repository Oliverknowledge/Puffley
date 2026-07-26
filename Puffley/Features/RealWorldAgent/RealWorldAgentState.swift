import Foundation

/// Drives one turn of the Real-World Recovery Agent loop and holds the single,
/// cancellable nudge it may surface. This is the seam the app wires a real signal
/// into; it owns the cooldown stamp and the fail-closed fallback, but delegates
/// every decision to `AgentActionPolicy` (the deterministic authority).
@MainActor
@Observable
public final class RealWorldAgentState {

    /// A surfaced, user-confirmable nudge (or `nil` = the agent is silent).
    public struct Nudge: Equatable {
        public let reason: String          // the calm one-liner
        public let actionID: AgentActionID // what a tap will start
        public let whyLine: String         // the visible provenance ("because…")
        public let provenance: AgentAuditRecord
        /// Claude's read — which of the person's OWN past moments today resembles.
        /// This is what makes the reasoning visible at the peak; empty for a bare
        /// deterministic fallback.
        public let interpretation: String
        /// The honest competing reading, if Claude offered one — kept so the nudge
        /// stays an offer, never a verdict.
        public let alternative: String?
        /// How many prior cravings the engine has in this exact context — the
        /// deterministic measure of how *established* the pattern is.
        public let priorCravingsInContext: Int
        /// The progressive-autonomy stage for this context — drives how much the
        /// nudge asks vs. does (learning → asks; trusted → already prepared;
        /// adaptive → curious again). Never overrides the deterministic engine.
        public let autonomy: AutonomyStage
    }

    public private(set) var pendingNudge: Nudge?

    private let config: AgentPolicyConfig
    private let onAccept: (AgentAuditRecord) -> Void
    private var lastFiredAt: Date?

    public init(config: AgentPolicyConfig = .default,
                onAccept: @escaping (AgentAuditRecord) -> Void = { _ in }) {
        self.config = config
        self.onAccept = onAccept
    }

    /// Run the loop for one signal: (already-derived) context → proposal → policy.
    /// `proposal` is Claude's validated output; pass `nil` when Claude is off or
    /// unavailable and the deterministic fallback should be tried instead. The
    /// whole path is fail-closed — no eligible proposal means silence.
    public func evaluate(context: RiskContext,
                         proposal: AgentProposal?,
                         permissions: AgentPermissions,
                         source: AgentAuditRecord.Source,
                         autonomy: AutonomyStage = .learning,
                         now: Date = Date()) {
        let effective = proposal ?? DeterministicAgentFallback.propose(context)
        let effectiveSource: AgentAuditRecord.Source = proposal != nil ? source : .deterministicFallback
        guard let effective else { pendingNudge = nil; return }

        switch AgentActionPolicy.decide(proposal: effective, context: context,
                                        permissions: permissions, config: config,
                                        source: effectiveSource, lastFiredAt: lastFiredAt, now: now) {
        case .surface(let action, let reason, let provenance):
            pendingNudge = Nudge(reason: reason, actionID: action,
                                 whyLine: Self.whyLine(context), provenance: provenance,
                                 interpretation: effective.contextInterpretation,
                                 alternative: effective.alternativeInterpretation,
                                 priorCravingsInContext: context.priorCravingsInContext,
                                 autonomy: autonomy)
        case .suppress:
            pendingNudge = nil
        }
    }

    /// The user confirmed — start the action, stamp the cooldown, clear the nudge.
    public func accept() {
        guard let nudge = pendingNudge else { return }
        lastFiredAt = nudge.provenance.decidedAt
        onAccept(nudge.provenance)
        pendingNudge = nil
    }

    /// The cancellation path — dismiss without acting. (No cooldown stamp: the
    /// user chose "not now", so a genuinely later signal may still surface.)
    public func dismiss() { pendingNudge = nil }

    /// The visible "why it appeared" line — every proactive message must show its
    /// reason, and it must be about a *past* pattern, never a claim about now.
    static func whyLine(_ context: RiskContext) -> String {
        "Because you left your saved \(context.placeLabel) location during a window that has preceded previous cravings."
    }
}

#if DEBUG
public extension RealWorldAgentState {
    /// Loads a demo-reliable "leaving work" turn into THIS agent — a strong,
    /// Claude-backed proposal that passes every gate, so the nudge is always
    /// present for a screenshot / end-to-end demo (its `accept()` therefore runs
    /// whatever real `onAccept` the router wired in).
    func loadDemoLeavingWork(now: Date = Date(), stage: AutonomyStage = .learning) {
        let context = RiskContext(
            signal: .leftSavedWorkRegion, placeLabel: "work", localHour: 17, weekday: 4,
            priorCravingsInContext: 6, preparation: .prepared, preparedDelayMinutes: 5,
            recentResisted: 4, recentLapsed: 1, firedAt: now,
            evidenceIDs: ["leftWork", "usualWindow", "priorCravings"])
        let proposal = AgentProposal(
            contextInterpretation: "Today looks more like the harder evenings you've had after work than the easy ones.",
            confidence: .high, supportingEvidenceIDs: ["leftWork", "usualWindow"],
            proposedActionID: .startPreparedPause,
            userFacingReason: "You've just left work, and this has been a difficult window before.",
            alternativeInterpretation: "It might just be an ordinary end to the day — so this is only an offer.")
        evaluate(context: context, proposal: proposal,
                 permissions: AgentPermissions(locationAuthorized: true, agentOptedIn: true, crisisActive: false),
                 source: .claude, autonomy: stage, now: now)
    }

    /// A standalone demo instance (for #Preview / the pure-nudge screenshot).
    static func demoLeavingWork(stage: AutonomyStage = .learning) -> RealWorldAgentState {
        let state = RealWorldAgentState()
        state.loadDemoLeavingWork(stage: stage)
        return state
    }
}
#endif

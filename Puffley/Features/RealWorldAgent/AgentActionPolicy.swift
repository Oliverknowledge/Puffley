import Foundation

/// Real-World Recovery Agent — the deterministic action policy (the execution
/// authority's gate). Claude *proposes*; this decides. Every gate the contract
/// requires lives here, in order, so a proposal can only ever become a surfaced,
/// user-confirmable nudge when ALL of them pass. Anything else is suppressed
/// silently — the agent never nags, and never claims to know the future.
///
/// This type is pure and synchronous (no I/O, no clock of its own) so every gate
/// is unit-testable: the caller passes `now`, `lastFiredAt`, permission and
/// consent state in. It is the Recovery Engine's boundary for real-world action.

/// Runtime permission + consent state the policy reads (never infers).
public struct AgentPermissions: Equatable, Sendable {
    /// The OS location authorization is sufficient for a location-sourced signal.
    public let locationAuthorized: Bool
    /// The user explicitly turned the agent on in Settings (opt-in, off by default).
    public let agentOptedIn: Bool
    /// A crisis screen is currently active — suppress every proactive nudge.
    public let crisisActive: Bool

    public init(locationAuthorized: Bool, agentOptedIn: Bool, crisisActive: Bool) {
        self.locationAuthorized = locationAuthorized
        self.agentOptedIn = agentOptedIn
        self.crisisActive = crisisActive
    }
}

/// Tunable thresholds. Defaults are conservative — the agent would rather stay
/// silent than fire on a weak signal.
public struct AgentPolicyConfig: Equatable, Sendable {
    public let minimumConfidence: AgentConfidence
    public let cooldown: TimeInterval
    public let contextFreshness: TimeInterval
    public let minimumPriorCravings: Int

    public init(minimumConfidence: AgentConfidence = .medium,
                cooldown: TimeInterval = 3 * 3600,
                contextFreshness: TimeInterval = 300,
                minimumPriorCravings: Int = 1) {
        self.minimumConfidence = minimumConfidence
        self.cooldown = cooldown
        self.contextFreshness = contextFreshness
        self.minimumPriorCravings = minimumPriorCravings
    }

    public static let `default` = AgentPolicyConfig()
}

/// The provenance record for one decision — the audit trail behind every "because…".
public struct AgentAuditRecord: Equatable, Sendable, Codable {
    public enum Source: String, Codable, Sendable { case claude, deterministicFallback }
    public let signal: RiskSignal
    public let placeLabel: String
    public let confidence: AgentConfidence
    public let actionID: AgentActionID
    public let reason: String
    public let citedEvidenceIDs: [String]
    public let decidedAt: Date
    public let source: Source
}

/// Why a proposal was NOT surfaced. Recorded (not shown) so the behaviour is
/// debuggable and testable without ever nagging the user.
public enum SuppressionReason: String, Equatable, Sendable {
    case notOptedIn
    case permissionDenied
    case actionNotAllowlisted
    case belowConfidence
    case staleContext
    case insufficientHistory
    case unprepared
    case onCooldown
    case crisisActive
}

/// The policy's verdict.
public enum PolicyDecision: Equatable, Sendable {
    /// Surface a single, cancellable, user-confirmable nudge for `actionID`.
    case surface(actionID: AgentActionID, reason: String, provenance: AgentAuditRecord)
    /// Stay silent. The reason is for the audit log/tests, never the user.
    case suppress(SuppressionReason)
}

public enum AgentActionPolicy {

    /// Decide whether a validated proposal becomes a surfaced nudge. Gates run in
    /// a deliberate order — the most protective first (crisis, consent,
    /// permission) so we never even evaluate a risky signal for a user who hasn't
    /// opted in or is in crisis.
    ///
    /// - Parameters:
    ///   - proposal: the validated (typed) Claude/fallback proposal.
    ///   - context: the on-device context the proposal was made against.
    ///   - permissions: OS + consent + crisis state.
    ///   - config: thresholds.
    ///   - source: where the proposal came from (for provenance).
    ///   - lastFiredAt: when the agent last surfaced (for cooldown); `nil` = never.
    ///   - now: the caller's clock.
    public static func decide(proposal: AgentProposal,
                              context: RiskContext,
                              permissions: AgentPermissions,
                              config: AgentPolicyConfig = .default,
                              source: AgentAuditRecord.Source,
                              lastFiredAt: Date?,
                              now: Date) -> PolicyDecision {

        // 1. Crisis suppression — nothing proactive during a crisis screen.
        if permissions.crisisActive { return .suppress(.crisisActive) }

        // 2. Consent — the agent is opt-in and off by default.
        if !permissions.agentOptedIn { return .suppress(.notOptedIn) }

        // 3. Permission — a location-sourced signal needs location authorization.
        if context.signal.requiresLocationPermission && !permissions.locationAuthorized {
            return .suppress(.permissionDenied)
        }

        // 4. Allowlist — belt-and-braces; the type system already constrains this.
        guard AgentActionID.allCases.contains(proposal.proposedActionID) else {
            return .suppress(.actionNotAllowlisted)
        }

        // 5. Confidence threshold.
        if proposal.confidence < config.minimumConfidence { return .suppress(.belowConfidence) }

        // 6. Context freshness — a late-delivered geofence event is worthless.
        if now.timeIntervalSince(context.firedAt) > config.contextFreshness {
            return .suppress(.staleContext)
        }

        // 7. Historical support — never fire on a context we've never seen.
        if context.priorCravingsInContext < config.minimumPriorCravings {
            return .suppress(.insufficientHistory)
        }

        // 8. Action feasibility — `startPreparedPause` needs a prepared plan.
        if proposal.proposedActionID == .startPreparedPause && context.preparation != .prepared {
            return .suppress(.unprepared)
        }

        // 9. Cooldown — no repeated nudges within the window (guards flapping
        //    region transitions and back-to-back signals).
        if let last = lastFiredAt, now.timeIntervalSince(last) < config.cooldown {
            return .suppress(.onCooldown)
        }

        // All gates passed → surface one confirmable nudge with full provenance.
        let record = AgentAuditRecord(
            signal: context.signal,
            placeLabel: context.placeLabel,
            confidence: proposal.confidence,
            actionID: proposal.proposedActionID,
            reason: proposal.userFacingReason,
            citedEvidenceIDs: proposal.supportingEvidenceIDs,
            decidedAt: now,
            source: source)
        return .surface(actionID: proposal.proposedActionID,
                        reason: proposal.userFacingReason,
                        provenance: record)
    }
}

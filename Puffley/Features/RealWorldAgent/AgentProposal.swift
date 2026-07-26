import Foundation

/// Real-World Recovery Agent — Claude's proposal contract (frozen, fail-closed).
///
/// Claude interprets the messy multi-signal `RiskContext` and proposes ONE
/// structured action. It never executes anything; it only fills this shape, which
/// is then validated and gated by the deterministic policy. Anything off-spec —
/// an unknown action, an ungrounded evidence citation, coercive/predictive
/// language — is rejected and the moment stays silent (fail-closed).

/// The raw wire shape returned by the proxy. Everything is a plain string here —
/// nothing is trusted until `AgentProposalValidator` has checked it. Keys map to
/// the server's `/v1/agent` JSON (`interpretation`, `alternativeInterpretation`,
/// `contradictingEvidenceIDs`, …); `proposedActionID` may be `"none"` when Claude
/// reasons that no action is warranted (an explicit no-action option).
public struct AgentProposalWire: Equatable, Sendable, Codable {
    public let contextInterpretation: String
    /// The most credible competing reading, or nil — Claude weighs it against the
    /// primary interpretation instead of asserting one story.
    public let alternativeInterpretation: String?
    public let confidence: String
    public let supportingEvidenceIDs: [String]
    /// Evidence that points the OTHER way (a dissimilar cluster / good outcomes).
    public let contradictingEvidenceIDs: [String]
    public let proposedActionID: String
    public let userFacingReason: String

    private enum CodingKeys: String, CodingKey {
        case contextInterpretation = "interpretation"
        case alternativeInterpretation, confidence, supportingEvidenceIDs
        case contradictingEvidenceIDs, proposedActionID, userFacingReason
    }

    public init(contextInterpretation: String, confidence: String,
                supportingEvidenceIDs: [String], proposedActionID: String,
                userFacingReason: String,
                alternativeInterpretation: String? = nil,
                contradictingEvidenceIDs: [String] = []) {
        self.contextInterpretation = contextInterpretation
        self.alternativeInterpretation = alternativeInterpretation
        self.confidence = confidence
        self.supportingEvidenceIDs = supportingEvidenceIDs
        self.contradictingEvidenceIDs = contradictingEvidenceIDs
        self.proposedActionID = proposedActionID
        self.userFacingReason = userFacingReason
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        contextInterpretation = try c.decode(String.self, forKey: .contextInterpretation)
        alternativeInterpretation = try c.decodeIfPresent(String.self, forKey: .alternativeInterpretation)
        confidence = try c.decode(String.self, forKey: .confidence)
        supportingEvidenceIDs = try c.decodeIfPresent([String].self, forKey: .supportingEvidenceIDs) ?? []
        contradictingEvidenceIDs = try c.decodeIfPresent([String].self, forKey: .contradictingEvidenceIDs) ?? []
        proposedActionID = try c.decode(String.self, forKey: .proposedActionID)
        userFacingReason = try c.decodeIfPresent(String.self, forKey: .userFacingReason) ?? ""
    }
}

/// A validated, typed proposal — the only thing the policy will consider. Carries
/// the full reasoning (primary + alternative interpretation, supporting +
/// contradicting evidence) so the provenance the user sees is the reasoning Claude
/// actually did, not a flattened headline.
public struct AgentProposal: Equatable, Sendable {
    public let contextInterpretation: String
    public let alternativeInterpretation: String?
    public let confidence: AgentConfidence
    public let supportingEvidenceIDs: [String]
    public let contradictingEvidenceIDs: [String]
    public let proposedActionID: AgentActionID
    public let userFacingReason: String

    public init(contextInterpretation: String, confidence: AgentConfidence,
                supportingEvidenceIDs: [String], proposedActionID: AgentActionID,
                userFacingReason: String,
                alternativeInterpretation: String? = nil,
                contradictingEvidenceIDs: [String] = []) {
        self.contextInterpretation = contextInterpretation
        self.alternativeInterpretation = alternativeInterpretation
        self.confidence = confidence
        self.supportingEvidenceIDs = supportingEvidenceIDs
        self.contradictingEvidenceIDs = contradictingEvidenceIDs
        self.proposedActionID = proposedActionID
        self.userFacingReason = userFacingReason
    }
}

/// The outcome of decoding + validating a raw agent proposal. Distinguishes the
/// three cases the loop must treat differently: a real action proposal, Claude's
/// *reasoned* decision that no action is warranted (respect it — stay silent, do
/// NOT fall back), and an off-spec response (reject → the caller may try the
/// deterministic fallback, i.e. the offline path).
public enum AgentProposalOutcome: Equatable, Sendable {
    case action(AgentProposal)
    case noAction(interpretation: String, alternative: String?)
}

/// Why a raw proposal was rejected (fail-closed → the moment is suppressed).
public enum AgentProposalRejection: String, Error, Equatable, Sendable {
    case unknownConfidence       // confidence not low|medium|high
    case actionNotAllowlisted    // proposedActionID not in the closed allowlist
    case emptyReason             // no user-facing reason
    case reasonTooLong           // reason exceeds the calm one-liner budget
    case evidenceNotGrounded     // cited an evidence ID the engine never provided
    case prohibitedLanguage      // predictive / coercive / certainty wording
}

/// Validates raw Claude output against the context it was given. Fail-closed:
/// any problem returns a rejection and the agent stays silent.
public enum AgentProposalValidator {
    /// Max length of the surfaced one-liner — keeps it a calm nudge, not a speech.
    static let maxReasonLength = 160

    public static func validate(_ wire: AgentProposalWire,
                                context: RiskContext) -> Result<AgentProposal, AgentProposalRejection> {
        guard let confidence = AgentConfidence(rawValue: wire.confidence) else {
            return .failure(.unknownConfidence)
        }
        guard let action = AgentActionID(rawValue: wire.proposedActionID) else {
            return .failure(.actionNotAllowlisted)
        }
        let reason = wire.userFacingReason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty else { return .failure(.emptyReason) }
        guard reason.count <= maxReasonLength else { return .failure(.reasonTooLong) }

        // Claude may only cite evidence the engine actually supplied — for BOTH
        // the supporting and the contradicting sets — so every citation the
        // reasoning rests on can be traced to a real signal.
        let grounded = Set(context.evidenceIDs)
        guard Set(wire.supportingEvidenceIDs).isSubset(of: grounded),
              Set(wire.contradictingEvidenceIDs).isSubset(of: grounded) else {
            return .failure(.evidenceNotGrounded)
        }

        // No prediction, certainty, or coercion anywhere the user could see or
        // that shapes the framing ("we know you're about to vape") — including the
        // alternative interpretation.
        guard !ProhibitedAgentLanguage.violates(reason),
              !ProhibitedAgentLanguage.violates(wire.contextInterpretation),
              !ProhibitedAgentLanguage.violates(wire.alternativeInterpretation ?? "") else {
            return .failure(.prohibitedLanguage)
        }

        return .success(AgentProposal(
            contextInterpretation: wire.contextInterpretation.trimmingCharacters(in: .whitespacesAndNewlines),
            confidence: confidence,
            supportingEvidenceIDs: wire.supportingEvidenceIDs,
            proposedActionID: action,
            userFacingReason: reason,
            alternativeInterpretation: wire.alternativeInterpretation?.trimmingCharacters(in: .whitespacesAndNewlines),
            contradictingEvidenceIDs: wire.contradictingEvidenceIDs))
    }

    /// The full three-way outcome the live client uses: a raw wire proposal becomes
    /// an action, Claude's reasoned *no-action*, or a rejection (fail-closed). The
    /// no-action path is a first-class result — Claude may look across the evidence
    /// and decide today doesn't warrant a nudge; we respect that and stay silent
    /// rather than second-guessing it with the deterministic fallback.
    public static func validateOutcome(_ wire: AgentProposalWire,
                                       context: RiskContext) -> Result<AgentProposalOutcome, AgentProposalRejection> {
        guard AgentConfidence(rawValue: wire.confidence) != nil else { return .failure(.unknownConfidence) }
        // Claude's explicit decline — valid, not a rejection.
        if wire.proposedActionID == "none" {
            let interp = wire.contextInterpretation.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !interp.isEmpty else { return .failure(.emptyReason) }
            guard !ProhibitedAgentLanguage.violates(interp),
                  !ProhibitedAgentLanguage.violates(wire.alternativeInterpretation ?? "") else {
                return .failure(.prohibitedLanguage)
            }
            // Even on no-action, cited evidence must be grounded.
            let grounded = Set(context.evidenceIDs)
            guard Set(wire.supportingEvidenceIDs).isSubset(of: grounded),
                  Set(wire.contradictingEvidenceIDs).isSubset(of: grounded) else {
                return .failure(.evidenceNotGrounded)
            }
            return .success(.noAction(interpretation: interp,
                                      alternative: wire.alternativeInterpretation?.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        return validate(wire, context: context).map { .action($0) }
    }
}

/// A denylist guarding the agent against predictive / certain / coercive framing.
/// The agent is observational: it names a *pattern that has preceded* cravings,
/// never a claim about what the user is about to do.
public enum ProhibitedAgentLanguage {
    static let phrases: [String] = [
        "we know", "you're about to", "you are about to", "about to vape",
        "you will vape", "you'll vape", "going to vape", "predict", "prediction",
        "definitely", "certain", "guaranteed", "always vape", "you need to",
        "you must", "detected that you", "we can tell"
    ]

    public static func violates(_ text: String) -> Bool {
        let lower = text.lowercased()
        return phrases.contains { lower.contains($0) }
    }
}

/// The offline / consent-off fallback. When Claude is unavailable or the user
/// hasn't enabled it, the agent may act ONLY on unambiguous deterministic
/// grounds — otherwise it stays silent. This keeps the whole loop fail-closed:
/// no model, no guessing.
public enum DeterministicAgentFallback {
    /// A conservative threshold — the fallback needs *stronger* standalone
    /// evidence than a Claude-backed proposal, since there is no interpretation.
    static let minimumPriorCravings = 3

    /// Returns a proposal ONLY when the context speaks for itself; `nil` = silent.
    public static func propose(_ context: RiskContext) -> AgentProposal? {
        guard context.preparation == .prepared,
              context.priorCravingsInContext >= minimumPriorCravings,
              context.signal.requiresLocationPermission || context.signal == .commuteStarted
        else { return nil }

        let reason = "You've just left \(context.placeLabel), and this has been a difficult window before."
        return AgentProposal(
            contextInterpretation: "Leaving \(context.placeLabel) has repeatedly come before a craving for you.",
            confidence: .medium,
            supportingEvidenceIDs: context.evidenceIDs,
            proposedActionID: .startPreparedPause,
            userFacingReason: reason)
    }
}

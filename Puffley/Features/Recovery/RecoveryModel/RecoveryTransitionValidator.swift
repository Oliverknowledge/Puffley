import Foundation

/// The Claude→state boundary for the closed loop. Every recovery-learning Claude
/// endpoint returns this structured shape; a deterministic validator turns it
/// into a trusted `RecoveryTransition`, MODIFIES it to an explicit no-change when
/// the evidence is too thin, or REJECTS it. Claude can never persist a hypothesis
/// or plan — only propose one. (`docs/closed-loop-architecture-contract.md` §Claude.)
public struct ClaudeTransitionProposal: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let proposedTransitionKind: String
    public let evidenceReferences: [String]
    public let confidence: RecoveryConfidence
    public let provenance: String
    public let uncertainty: String
    public let allowsNoChange: Bool
    /// Minimal typed fields for the proposed transition (kept small on purpose).
    public let payload: [String: String]

    public init(schemaVersion: Int, proposedTransitionKind: String, evidenceReferences: [String],
                confidence: RecoveryConfidence, provenance: String, uncertainty: String,
                allowsNoChange: Bool, payload: [String: String]) {
        self.schemaVersion = schemaVersion; self.proposedTransitionKind = proposedTransitionKind
        self.evidenceReferences = evidenceReferences; self.confidence = confidence
        self.provenance = provenance; self.uncertainty = uncertainty
        self.allowsNoChange = allowsNoChange; self.payload = payload
    }
}

public enum RecoveryTransitionRejection: String, Error, Equatable, Sendable {
    case unsupportedSchemaVersion
    case unknownTransitionKind
    case evidenceNotGrounded
    case belowConfidenceForStrengthen
    case missingPayload
    case targetNotFound
}

/// The deterministic validator. Returns the trusted transition to apply — which
/// may be a *modified* `noChangeInsufficientEvidence` rather than what Claude
/// asked for.
public enum RecoveryTransitionValidator {
    public static let supportedSchemaVersion = PersonalRecoveryState.currentVersion
    /// Strengthening a hypothesis (raising confidence) needs real support.
    public static let minimumConfidenceToStrengthen: RecoveryConfidence = .medium

    public static func validate(_ proposal: ClaudeTransitionProposal,
                                against state: PersonalRecoveryState)
        -> Result<RecoveryTransition, RecoveryTransitionRejection> {

        guard proposal.schemaVersion == supportedSchemaVersion else {
            return .failure(.unsupportedSchemaVersion)
        }

        // Cited evidence must exist in the model — no fabricated support. (Empty
        // is allowed for kinds that don't assert evidence, e.g. a question.)
        if !proposal.evidenceReferences.isEmpty,
           !Set(proposal.evidenceReferences).isSubset(of: state.knownEvidenceIDs) {
            return .failure(.evidenceNotGrounded)
        }

        switch proposal.proposedTransitionKind {
        case "hypothesisCreated":
            guard let statement = nonEmpty(proposal.payload["statement"]) else { return .failure(.missingPayload) }
            // Too little to assert? If Claude allowed it, downgrade to no-change.
            if proposal.confidence == .insufficient {
                return proposal.allowsNoChange
                    ? .success(.noChangeInsufficientEvidence(reason: "not enough evidence to name a pattern yet"))
                    : .failure(.belowConfidenceForStrengthen)
            }
            return .success(.hypothesisCreated(RecoveryHypothesis(
                statement: statement, confidence: proposal.confidence,
                supportingEvidenceIDs: proposal.evidenceReferences)))

        case "hypothesisStrengthened":
            guard let idString = proposal.payload["hypothesisID"], let id = UUID(uuidString: idString)
            else { return .failure(.missingPayload) }
            guard state.hypotheses.contains(where: { $0.id == id && $0.status == .active })
            else { return .failure(.targetNotFound) }
            guard proposal.confidence >= minimumConfidenceToStrengthen else {
                return proposal.allowsNoChange
                    ? .success(.noChangeInsufficientEvidence(reason: "confidence too low to strengthen"))
                    : .failure(.belowConfidenceForStrengthen)
            }
            return .success(.hypothesisStrengthened(id: id, evidenceIDs: proposal.evidenceReferences))

        case "triggerShiftDetected":
            guard let place = nonEmpty(proposal.payload["placeLabel"]),
                  let sh = intVal(proposal.payload["startHour"]),
                  let eh = intVal(proposal.payload["endHour"]) else { return .failure(.missingPayload) }
            return .success(.triggerShiftDetected(HighRiskContext(
                placeLabel: place, startHour: sh, endHour: eh,
                confidence: proposal.confidence, supportingEvidenceIDs: proposal.evidenceReferences)))

        case "learningQuestionCreated":
            guard let q = nonEmpty(proposal.payload["question"]) else { return .failure(.missingPayload) }
            let hypID = proposal.payload["hypothesisID"].flatMap(UUID.init(uuidString:))
            return .success(.learningQuestionCreated(LearningQuestion(question: q, relatedHypothesisID: hypID)))

        case "noChangeInsufficientEvidence":
            return .success(.noChangeInsufficientEvidence(
                reason: proposal.payload["reason"] ?? "not enough evidence"))

        default:
            return .failure(.unknownTransitionKind)
        }
    }

    // MARK: helpers
    private static func nonEmpty(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }
    private static func intVal(_ s: String?) -> Int? { s.flatMap(Int.init) }
}

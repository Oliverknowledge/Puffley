import Foundation

/// The explicit state-transition model for the closed loop. Every change to
/// `PersonalRecoveryState` is one of these, applied by the pure
/// `RecoveryStateReducer` and recorded as a `RecoveryTransitionRecord` — so the
/// whole history is auditable and can be replayed/reversed. Claude may *propose*
/// a transition (`ClaudeTransitionProposal`), but a deterministic validator must
/// accept, modify, or reject it before the reducer ever runs.
public enum RecoveryTransition: Equatable, Sendable {
    case evidenceAdded(hypothesisID: UUID, evidenceIDs: [String])
    case hypothesisCreated(RecoveryHypothesis)
    case hypothesisStrengthened(id: UUID, evidenceIDs: [String])
    case hypothesisWeakened(id: UUID)
    case hypothesisRejected(id: UUID)
    case triggerShiftDetected(HighRiskContext)
    case learningQuestionCreated(LearningQuestion)
    case experimentStarted(BehaviouralExperiment)
    case experimentCompleted(id: UUID)
    case episodeRecorded(EpisodeSummary)
    case preparationReconsidered(reason: String)
    case planUpdated(reason: String)
    case noChangeInsufficientEvidence(reason: String)

    /// A stable label for the audit log and tests.
    public var kind: String {
        switch self {
        case .evidenceAdded: "evidenceAdded"
        case .hypothesisCreated: "hypothesisCreated"
        case .hypothesisStrengthened: "hypothesisStrengthened"
        case .hypothesisWeakened: "hypothesisWeakened"
        case .hypothesisRejected: "hypothesisRejected"
        case .triggerShiftDetected: "triggerShiftDetected"
        case .learningQuestionCreated: "learningQuestionCreated"
        case .experimentStarted: "experimentStarted"
        case .experimentCompleted: "experimentCompleted"
        case .episodeRecorded: "episodeRecorded"
        case .preparationReconsidered: "preparationReconsidered"
        case .planUpdated: "planUpdated"
        case .noChangeInsufficientEvidence: "noChangeInsufficientEvidence"
        }
    }

    /// True for transitions that assert something changed (vs. an explicit no-op).
    public var isChange: Bool {
        if case .noChangeInsufficientEvidence = self { return false }
        return true
    }
}

/// The audit entry for one applied transition — the provenance record.
public struct RecoveryTransitionRecord: Equatable, Sendable {
    public enum Source: String, Sendable { case claude, engine, user }
    public let kind: String
    public let source: Source
    public let appliedAt: Date
    public let evidenceIDs: [String]
    public let changed: Bool
}

/// The pure reducer — the ONLY thing that mutates recovery state. Deterministic,
/// synchronous, side-effect-free, so replaying a base state + a transition list
/// reconstructs any point in history (auditable + reversible).
public enum RecoveryStateReducer {
    private static let maxRecentEpisodes = 20

    public static func apply(_ transition: RecoveryTransition,
                             to state: PersonalRecoveryState) -> PersonalRecoveryState {
        var s = state
        switch transition {
        case .evidenceAdded(let id, let evidence):
            mutateHypothesis(&s, id) { $0.supportingEvidenceIDs = union($0.supportingEvidenceIDs, evidence) }
        case .hypothesisCreated(let h):
            if !s.hypotheses.contains(where: { $0.id == h.id }) { s.hypotheses.append(h) }
        case .hypothesisStrengthened(let id, let evidence):
            mutateHypothesis(&s, id) {
                $0.confidence = $0.confidence.strengthened
                $0.supportingEvidenceIDs = union($0.supportingEvidenceIDs, evidence)
            }
        case .hypothesisWeakened(let id):
            mutateHypothesis(&s, id) { $0.confidence = $0.confidence.weakened }
        case .hypothesisRejected(let id):
            mutateHypothesis(&s, id) { $0.status = .rejected }
        case .triggerShiftDetected(let ctx):
            // Upsert by place label — a shift replaces the prior window for that place.
            if let i = s.highRiskContexts.firstIndex(where: { $0.placeLabel == ctx.placeLabel }) {
                s.highRiskContexts[i] = ctx
            } else {
                s.highRiskContexts.append(ctx)
            }
        case .learningQuestionCreated(let q):
            if !s.learningQuestions.contains(where: { $0.id == q.id }) { s.learningQuestions.append(q) }
        case .experimentStarted(let e):
            if let i = s.experiments.firstIndex(where: { $0.id == e.id }) { s.experiments[i] = e }
            else { s.experiments.append(e) }
        case .experimentCompleted(let id):
            if let i = s.experiments.firstIndex(where: { $0.id == id }) {
                s.experiments[i].status = .completed
                if s.experiments[i].completedAt == nil { s.experiments[i].completedAt = Date() }
            }
        case .episodeRecorded(let e):
            s.recentEpisodes.removeAll { $0.id == e.id }
            s.recentEpisodes.append(e)
            if s.recentEpisodes.count > maxRecentEpisodes {
                s.recentEpisodes.removeFirst(s.recentEpisodes.count - maxRecentEpisodes)
            }
        case .preparationReconsidered, .planUpdated, .noChangeInsufficientEvidence:
            break // audit-only; no state field changes (plan lives in Preparation)
        }
        return s
    }

    /// Apply and produce the audit record in one step.
    public static func applied(_ transition: RecoveryTransition, to state: PersonalRecoveryState,
                               source: RecoveryTransitionRecord.Source, now: Date = Date())
        -> (state: PersonalRecoveryState, record: RecoveryTransitionRecord) {
        let next = apply(transition, to: state)
        let record = RecoveryTransitionRecord(kind: transition.kind, source: source,
                                              appliedAt: now, evidenceIDs: evidence(of: transition),
                                              changed: transition.isChange)
        return (next, record)
    }

    // MARK: helpers
    private static func mutateHypothesis(_ s: inout PersonalRecoveryState, _ id: UUID,
                                         _ change: (inout RecoveryHypothesis) -> Void) {
        guard let i = s.hypotheses.firstIndex(where: { $0.id == id }) else { return }
        change(&s.hypotheses[i])
    }
    private static func union(_ a: [String], _ b: [String]) -> [String] {
        var seen = Set(a); var out = a
        for x in b where !seen.contains(x) { seen.insert(x); out.append(x) }
        return out
    }
    private static func evidence(of t: RecoveryTransition) -> [String] {
        switch t {
        case .evidenceAdded(_, let e), .hypothesisStrengthened(_, let e): e
        case .hypothesisCreated(let h): h.supportingEvidenceIDs
        case .triggerShiftDetected(let c): c.supportingEvidenceIDs
        default: []
        }
    }
}

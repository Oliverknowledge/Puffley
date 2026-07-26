import Foundation

/// Replay → Learning. A completed episode's reconstruction becomes a *structured
/// learning candidate* (proposed by Claude or the deterministic fallback),
/// validated against the actual replay event IDs and the shared model, then
/// turned into explicit transitions — or an explicit no-change. Claude prose never
/// mutates state; a single replay normally *adds evidence*, and only the frozen
/// `PlanUpdateEligibility` policy lets a plan actually move.

/// Claude's structured output. Grounded in exact replay event IDs; it may not
/// assert causality, invent context, or directly strengthen/override a plan.
public struct ReplayLearningCandidate: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let candidateType: String     // evidence | lowConfidenceHypothesis | strengthen | weaken | question | noChange
    public let contextKey: String
    public let claim: String
    public let confidence: RecoveryConfidence
    public let supportingReplayEventIDs: [String]
    public let supportingEpisodeIDs: [String]
    public let contradictingEvidenceIDs: [String]
    public let unresolvedQuestion: String?
    public let proposedTransition: String
    public let proposedPlanImpact: String   // none | reconsider | update
    public let noChangeReason: String?

    public init(schemaVersion: Int, candidateType: String, contextKey: String, claim: String,
                confidence: RecoveryConfidence, supportingReplayEventIDs: [String],
                supportingEpisodeIDs: [String], contradictingEvidenceIDs: [String],
                unresolvedQuestion: String?, proposedTransition: String, proposedPlanImpact: String,
                noChangeReason: String?) {
        self.schemaVersion = schemaVersion; self.candidateType = candidateType
        self.contextKey = contextKey; self.claim = claim; self.confidence = confidence
        self.supportingReplayEventIDs = supportingReplayEventIDs
        self.supportingEpisodeIDs = supportingEpisodeIDs
        self.contradictingEvidenceIDs = contradictingEvidenceIDs
        self.unresolvedQuestion = unresolvedQuestion; self.proposedTransition = proposedTransition
        self.proposedPlanImpact = proposedPlanImpact; self.noChangeReason = noChangeReason
    }
}

public enum ReplayLearningRejection: String, Error, Equatable, Sendable {
    case unsupportedSchemaVersion
    case unknownCandidateType
    case replayEventNotGrounded     // cited a replay event that isn't in this replay
    case episodeNotGrounded         // cited an episode the model doesn't have
    case confidenceCeilingExceeded  // too little evidence for the claimed confidence
    case missingContext
}

public enum ReplayLearning {

    public static let schemaVersion = 1
    /// A claim above `low` needs at least this much distinct-day support.
    public static let minDaysForMediumPlus = 2
    /// A single supporting episode can never exceed `low` — one replay ≠ a pattern.
    static func confidenceCeiling(episodes: Int, distinctDays: Int) -> RecoveryConfidence {
        if episodes <= 1 { return .low }
        if distinctDays < minDaysForMediumPlus { return .low }
        return .high
    }

    public struct Result: Equatable {
        public let transitions: [RecoveryTransition]
        public let whatHappened: String
        public let whatLearned: String
        public let whatChangesNext: String
        public let planUpdated: Bool
        public var changed: Bool {
            transitions.contains { switch $0 {
                case .episodeRecorded, .noChangeInsufficientEvidence: false
                default: true } }
        }
    }

    // MARK: Validate (Claude proposes; this decides)

    /// Validate a candidate against the replay's real event IDs and the state.
    public static func validate(_ candidate: ReplayLearningCandidate,
                                replayEventIDs: Set<String>,
                                state: PersonalRecoveryState) -> Swift.Result<ReplayLearningCandidate, ReplayLearningRejection> {
        guard candidate.schemaVersion == schemaVersion else { return .failure(.unsupportedSchemaVersion) }
        guard ["evidence", "lowConfidenceHypothesis", "strengthen", "weaken", "question", "noChange"]
            .contains(candidate.candidateType) else { return .failure(.unknownCandidateType) }
        guard !candidate.contextKey.isEmpty else { return .failure(.missingContext) }
        // Grounding: replay events must be from THIS replay; episodes must exist.
        guard Set(candidate.supportingReplayEventIDs).isSubset(of: replayEventIDs) else {
            return .failure(.replayEventNotGrounded)
        }
        let episodeIDs = Set(state.recentEpisodes.map(\.id.uuidString))
        guard Set(candidate.supportingEpisodeIDs).isSubset(of: episodeIDs) else {
            return .failure(.episodeNotGrounded)
        }
        // Confidence ceiling: one replay must not become a stable, high-confidence pattern.
        let epCount = state.episodes(inContext: candidate.contextKey).count
        let days = state.distinctDays(inContext: candidate.contextKey)
        if candidate.confidence > confidenceCeiling(episodes: epCount, distinctDays: days) {
            return .failure(.confidenceCeilingExceeded)
        }
        return .success(candidate)
    }

    // MARK: Apply (validated candidate → transitions + user-facing result)

    public static func apply(candidate: ReplayLearningCandidate, replayEventIDs: Set<String>,
                             state: PersonalRecoveryState, now: Date = Date(),
                             calendar: Calendar = .current) -> Result {
        // Validation failure → fail-closed to an explicit no-change.
        guard case .success = validate(candidate, replayEventIDs: replayEventIDs, state: state) else {
            return Result(transitions: [.noChangeInsufficientEvidence(reason: "learning proposal rejected")],
                          whatHappened: happened(candidate),
                          whatLearned: "Puffley couldn't safely act on that reconstruction.",
                          whatChangesNext: "No change yet — we need more evidence.", planUpdated: false)
        }

        let key = candidate.contextKey
        let contextEpisodes = state.episodes(inContext: key)
        let evidenceIDs = candidate.supportingEpisodeIDs + candidate.supportingReplayEventIDs
        let existing = state.hypotheses.first { $0.statement == claimStatement(key) && $0.status == .active }

        switch candidate.candidateType {
        case "weaken":
            // A contradiction: weaken the hypothesis, never flip the plan (hysteresis).
            var ts: [RecoveryTransition] = []
            if let h = existing { ts.append(.hypothesisWeakened(id: h.id)) }
            ts.append(.preparationReconsidered(reason: "a contradicting episode in \(key)"))
            return Result(transitions: ts, whatHappened: happened(candidate),
                          whatLearned: "Leaving \(key) didn't fit the usual pattern this time — that's useful to know.",
                          whatChangesNext: "The plan stays as it is; Puffley is a little less sure of this window.",
                          planUpdated: false)

        case "question":
            let q = LearningQuestion(question: candidate.unresolvedQuestion ?? "Did something make \(key) harder this time?")
            return Result(transitions: [.learningQuestionCreated(q)], whatHappened: happened(candidate),
                          whatLearned: "One thing would help Puffley tell two explanations apart.",
                          whatChangesNext: "One question would help.", planUpdated: false)

        case "strengthen", "lowConfidenceHypothesis", "evidence":
            // First sighting with nothing to build on → an honest no-change.
            if existing == nil && candidate.candidateType == "evidence" {
                return Result(transitions: [.noChangeInsufficientEvidence(reason: "first sighting")],
                              whatHappened: happened(candidate),
                              whatLearned: "Puffley noted this moment; there isn't a pattern yet.",
                              whatChangesNext: "No change yet — we need more evidence.", planUpdated: false)
            }
            var ts: [RecoveryTransition] = []
            // Add/strengthen the hypothesis (evidence accrues; confidence is gated).
            if let h = existing {
                ts.append(.hypothesisStrengthened(id: h.id, evidenceIDs: evidenceIDs))
            } else {
                ts.append(.hypothesisCreated(RecoveryHypothesis(
                    statement: claimStatement(key), confidence: .low, supportingEvidenceIDs: evidenceIDs)))
            }
            // Plan update ONLY if the frozen eligibility policy passes.
            let window = learnedWindow(key: key, episodes: contextEpisodes, evidenceIDs: evidenceIDs)
            let eligible = PlanUpdateEligibility.evaluate(context: window, state: state, now: now, calendar: calendar)
            if candidate.proposedPlanImpact == "update", case .success = eligible {
                ts.append(.triggerShiftDetected(window))
                ts.append(.planUpdated(reason: "leaving \(key) has preceded your cravings"))
                return Result(transitions: ts, whatHappened: happened(candidate),
                              whatLearned: "Leaving \(key) has now preceded cravings across \(state.distinctDays(inContext: key)) days.",
                              whatChangesNext: "Tomorrow's preparation has been updated to pre-arm before you leave \(key).",
                              planUpdated: true)
            } else {
                ts.append(.preparationReconsidered(reason: "not yet enough to change the plan"))
                return Result(transitions: ts, whatHappened: happened(candidate),
                              whatLearned: "Puffley added this to what it's seen about leaving \(key).",
                              whatChangesNext: "Evidence was added, but the plan stays the same.", planUpdated: false)
            }

        default: // "noChange"
            return Result(transitions: [.noChangeInsufficientEvidence(reason: candidate.noChangeReason ?? "insufficient evidence")],
                          whatHappened: happened(candidate),
                          whatLearned: "Puffley noted this moment; there isn't a clear pattern yet.",
                          whatChangesNext: "No change yet — we need more evidence.", planUpdated: false)
        }
    }

    // MARK: Deterministic fallback candidate (offline / no Claude)

    /// Build a conservative candidate from the replay + state alone. `state` must
    /// already include the just-completed episode.
    public static func deterministicCandidate(episode: EpisodeSummary, replayEventIDs: Set<String>,
                                              state: PersonalRecoveryState,
                                              calendar: Calendar = .current) -> ReplayLearningCandidate {
        let key = episode.placeLabel
        let episodes = state.episodes(inContext: key)
        let days = state.distinctDays(inContext: key, calendar: calendar)
        let episodeIDs = episodes.map(\.id.uuidString)
        let replayIDs = Array(replayEventIDs.prefix(3))

        let type: String
        let impact: String
        let confidence: RecoveryConfidence

        if episode.outcome == "vaped" {
            type = "weaken"; impact = "reconsider"; confidence = .low
        } else if episodes.count <= 1 {
            type = "evidence"; impact = "none"; confidence = .low
        } else if days < minDaysForMediumPlus {
            type = "lowConfidenceHypothesis"; impact = "reconsider"; confidence = .low
        } else {
            type = "strengthen"; impact = "update"; confidence = confidenceCeiling(episodes: episodes.count, distinctDays: days)
        }

        return ReplayLearningCandidate(
            schemaVersion: schemaVersion, candidateType: type, contextKey: key,
            claim: claimStatement(key), confidence: confidence,
            supportingReplayEventIDs: replayIDs, supportingEpisodeIDs: episodeIDs,
            contradictingEvidenceIDs: episode.outcome == "vaped" ? [episode.id.uuidString] : [],
            unresolvedQuestion: episode.outcome == "vaped" ? "Would starting the pause earlier help when you leave \(key)?" : nil,
            proposedTransition: type, proposedPlanImpact: impact, noChangeReason: nil)
    }

    // MARK: helpers
    static func claimStatement(_ key: String) -> String { "Leaving \(key) has preceded a craving." }

    private static func learnedWindow(key: String, episodes: [EpisodeSummary], evidenceIDs: [String]) -> HighRiskContext {
        let hours = episodes.map(\.localHour)
        let start = (hours.min() ?? 12)
        let end = (hours.max() ?? 12) + 1
        return HighRiskContext(placeLabel: key, startHour: max(0, start - 1), endHour: min(24, end),
                               confidence: .medium, supportingEvidenceIDs: evidenceIDs)
    }
    private static func happened(_ c: ReplayLearningCandidate) -> String {
        "You replayed a moment around leaving \(c.contextKey)."
    }
}

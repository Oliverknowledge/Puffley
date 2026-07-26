import Foundation

/// The shared source of truth for the closed-loop recovery system
/// (`docs/closed-loop-architecture-contract.md`). Every feature — Replay,
/// Patterns, Prepare, the real-world agent, Progress — is a *view onto* this one
/// evolving model, not a parallel copy of it. Only the deterministic reducer
/// (`RecoveryStateReducer`) may change it, and only via an audited
/// `RecoveryTransition`; Claude proposes transitions but never mutates state
/// directly. The Recovery Engine stays authoritative for thresholds and safety.

/// One confidence scale for the whole system (replacing the per-feature scales
/// that used to disagree). Ordered so thresholds are comparable everywhere.
public enum RecoveryConfidence: String, Codable, Equatable, Sendable, Comparable {
    case insufficient, low, medium, high
    private var rank: Int {
        switch self { case .insufficient: 0; case .low: 1; case .medium: 2; case .high: 3 }
    }
    public static func < (l: Self, r: Self) -> Bool { l.rank < r.rank }
    /// One notch up / down, clamped — how a strengthen/weaken transition moves it.
    var strengthened: RecoveryConfidence {
        switch self { case .insufficient: .low; case .low: .medium; case .medium, .high: .high }
    }
    var weakened: RecoveryConfidence {
        switch self { case .high: .medium; case .medium: .low; case .low, .insufficient: .insufficient }
    }
}

/// A behavioural hypothesis Puffley is tracking (e.g. "leaving work precedes a
/// craving"). Confidence and the evidence behind it live together so nothing is
/// asserted without traceable support.
public struct RecoveryHypothesis: Identifiable, Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable { case active, rejected }
    public let id: UUID
    public var statement: String
    public var confidence: RecoveryConfidence
    public var supportingEvidenceIDs: [String]
    public var status: Status

    public init(id: UUID = UUID(), statement: String, confidence: RecoveryConfidence,
                supportingEvidenceIDs: [String], status: Status = .active) {
        self.id = id; self.statement = statement; self.confidence = confidence
        self.supportingEvidenceIDs = supportingEvidenceIDs; self.status = status
    }
}

/// A context the model believes is high-risk (user-labelled place + a window).
public struct HighRiskContext: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var placeLabel: String
    public var startHour: Int
    public var endHour: Int
    public var confidence: RecoveryConfidence
    public var supportingEvidenceIDs: [String]

    public init(id: UUID = UUID(), placeLabel: String, startHour: Int, endHour: Int,
                confidence: RecoveryConfidence, supportingEvidenceIDs: [String]) {
        self.id = id; self.placeLabel = placeLabel; self.startHour = startHour
        self.endHour = endHour; self.confidence = confidence
        self.supportingEvidenceIDs = supportingEvidenceIDs
    }
}

/// One high-value clarifying question the system wants answered (never a chatbot
/// prompt — a single, discardable ask that would resolve a real ambiguity).
public struct LearningQuestion: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var question: String
    public var relatedHypothesisID: UUID?
    public var fromEpisodeID: UUID?
    public init(id: UUID = UUID(), question: String, relatedHypothesisID: UUID? = nil, fromEpisodeID: UUID? = nil) {
        self.id = id; self.question = question
        self.relatedHypothesisID = relatedHypothesisID; self.fromEpisodeID = fromEpisodeID
    }
}

/// A small behavioural experiment the system is running and will update over time.
public struct BehaviouralExperiment: Identifiable, Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable { case proposed, active, completed }
    public let id: UUID
    public var statement: String
    public var status: Status
    public var startedAt: Date?
    public var completedAt: Date?
    public init(id: UUID = UUID(), statement: String, status: Status = .proposed,
                startedAt: Date? = nil, completedAt: Date? = nil) {
        self.id = id; self.statement = statement; self.status = status
        self.startedAt = startedAt; self.completedAt = completedAt
    }
}

/// A compact record of one closed-loop episode — the trace from first signal to
/// learning. The full lifecycle links here so a user/developer can follow it.
public struct EpisodeSummary: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var sensedSignal: String        // e.g. "leftSavedWorkRegion"
    public var placeLabel: String          // the user's own label ("work"); "" if none
    public var localHour: Int              // coarse hour the episode occurred (0–23)
    public var source: String              // provenance: "claude" | "deterministicFallback" | "manual"
    public var interpretation: String      // Claude/engine reading
    public var proposedActionID: String    // from the allowlist
    public var accepted: Bool?             // user acceptance (nil = not surfaced / undecided)
    public var outcome: String?            // "passed" | "vaped" | "stillCraving" | nil
    public var learningApplied: String     // human-readable "what changed", or "no change"
    public var occurredAt: Date
    /// Optional categorical tag for this episode's "kind" ("mentalExhaustion",
    /// "socialPressure", …) — the cluster label the Real-World Agent reasons across.
    /// Optional + synthesized Codable decodes absent keys to nil, so older persisted
    /// state stays readable.
    public var descriptor: String?

    public init(id: UUID = UUID(), sensedSignal: String, placeLabel: String = "", localHour: Int = 0,
                source: String, interpretation: String, proposedActionID: String, accepted: Bool?,
                outcome: String?, learningApplied: String, occurredAt: Date, descriptor: String? = nil) {
        self.id = id; self.sensedSignal = sensedSignal; self.placeLabel = placeLabel
        self.localHour = localHour; self.source = source
        self.interpretation = interpretation; self.proposedActionID = proposedActionID
        self.accepted = accepted; self.outcome = outcome
        self.learningApplied = learningApplied; self.occurredAt = occurredAt
        self.descriptor = descriptor
    }
}

/// The evolving recovery state. Value type + `Codable` so it can be persisted as a
/// single document and reconstructed by replaying its transition log (making every
/// change auditable and reversible). One place — no parallel copies per feature.
public struct PersonalRecoveryState: Codable, Equatable, Sendable {
    /// Schema version — bumped on any shape change so persistence can migrate.
    public var version: Int
    public var hypotheses: [RecoveryHypothesis]
    public var highRiskContexts: [HighRiskContext]
    public var learningQuestions: [LearningQuestion]
    public var experiments: [BehaviouralExperiment]
    public var recentEpisodes: [EpisodeSummary]
    /// Actions the deterministic policy currently permits the agent to propose.
    public var allowedActionIDs: [String]
    /// When the preparation window was last changed by learning — for hysteresis
    /// against oscillation. Optional so older stored documents decode unchanged.
    public var planChangedAt: Date?

    public static let currentVersion = 1
    public static let empty = PersonalRecoveryState(
        version: currentVersion, hypotheses: [], highRiskContexts: [],
        learningQuestions: [], experiments: [], recentEpisodes: [],
        allowedActionIDs: [AgentActionID.startPreparedPause.rawValue])

    public init(version: Int, hypotheses: [RecoveryHypothesis], highRiskContexts: [HighRiskContext],
                learningQuestions: [LearningQuestion], experiments: [BehaviouralExperiment],
                recentEpisodes: [EpisodeSummary], allowedActionIDs: [String],
                planChangedAt: Date? = nil) {
        self.version = version; self.hypotheses = hypotheses; self.highRiskContexts = highRiskContexts
        self.learningQuestions = learningQuestions; self.experiments = experiments
        self.recentEpisodes = recentEpisodes; self.allowedActionIDs = allowedActionIDs
        self.planChangedAt = planChangedAt
    }

    // MARK: Evidence accounting per context (for the plan-update eligibility policy)

    /// Episodes recorded for a context key (the user's place label).
    public func episodes(inContext contextKey: String) -> [EpisodeSummary] {
        recentEpisodes.filter { $0.placeLabel == contextKey }
    }
    /// Distinct calendar days with an episode in this context — a single busy day
    /// must not look like a stable pattern.
    public func distinctDays(inContext contextKey: String, calendar: Calendar = .current) -> Int {
        Set(episodes(inContext: contextKey).map { calendar.startOfDay(for: $0.occurredAt) }).count
    }
    /// The most recent episode date for a context (for recency checks).
    public func mostRecentEpisodeDate(inContext contextKey: String) -> Date? {
        episodes(inContext: contextKey).map(\.occurredAt).max()
    }

    /// Every stable ID the model can back as evidence — a Claude-proposed
    /// transition may only cite these (checked by the validator), so learning is
    /// never fabricated.
    public var knownEvidenceIDs: Set<String> {
        var ids = Set<String>()
        recentEpisodes.forEach { ids.insert($0.id.uuidString) }
        hypotheses.forEach { ids.formUnion($0.supportingEvidenceIDs) }
        highRiskContexts.forEach { ids.formUnion($0.supportingEvidenceIDs) }
        return ids
    }
}

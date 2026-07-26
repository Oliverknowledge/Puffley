import Foundation

/// Personal Patterns domain types (personal-patterns contract §3, §4). All numbers,
/// tiers, and eligibility are produced by `PersonalPatternsEngine` — never Claude.
/// Everything here is descriptive/observational; nothing asserts causality.

public enum FindingKind: String, Equatable, Sendable {
    case contextIntervention   // "a 5-min pause was followed by passing in 6 of 9 after-work moments"
    case hardestContext        // "work-related cravings have been harder lately"
    case preparedComparison    // prepared vs unprepared, both arms qualified
    case planFollowThrough     // follow-through within a context
}

/// Observation strength. `.none` means the finding is suppressed (cold-start).
public enum PatternConfidence: String, Equatable, Sendable {
    case none, early, moderate
}

/// Why a finding was suppressed or a comparison withheld (drives honest copy).
public enum LimitationReason: String, Equatable, Sendable {
    case insufficientAttempts, insufficientDistinctDays, unstableLogging
    case insufficientComparison, tiedResults
}

/// Two observed arms shown side-by-side, never ranked as "better" (§4 tie rule).
public struct PatternComparison: Equatable, Sendable {
    public let aLabel: String
    public let aPassed: Int
    public let aTotal: Int
    public let bLabel: String
    public let bPassed: Int
    public let bTotal: Int
    public init(aLabel: String, aPassed: Int, aTotal: Int, bLabel: String, bPassed: Int, bTotal: Int) {
        self.aLabel = aLabel; self.aPassed = aPassed; self.aTotal = aTotal
        self.bLabel = bLabel; self.bPassed = bPassed; self.bTotal = bTotal
    }
}

public struct PersonalPatternFinding: Identifiable, Equatable, Sendable {
    public let id: String
    public let kind: FindingKind
    public let contextLabel: String
    public let interventionLabel: String?
    public let passedCount: Int
    public let totalCount: Int
    public let distinctDays: Int
    public let observationStart: Date
    public let observationEnd: Date
    public let confidence: PatternConfidence
    public let comparison: PatternComparison?
    public let limitationReason: LimitationReason?

    public init(id: String, kind: FindingKind, contextLabel: String, interventionLabel: String?,
                passedCount: Int, totalCount: Int, distinctDays: Int,
                observationStart: Date, observationEnd: Date, confidence: PatternConfidence,
                comparison: PatternComparison? = nil, limitationReason: LimitationReason? = nil) {
        self.id = id; self.kind = kind; self.contextLabel = contextLabel
        self.interventionLabel = interventionLabel; self.passedCount = passedCount
        self.totalCount = totalCount; self.distinctDays = distinctDays
        self.observationStart = observationStart; self.observationEnd = observationEnd
        self.confidence = confidence; self.comparison = comparison; self.limitationReason = limitationReason
    }
}

/// A per-context cold-start state (§0 P4): how close a context is to an early observation.
public struct LearningState: Identifiable, Equatable, Sendable {
    public let id: String
    public let contextLabel: String
    public let attemptsSoFar: Int
    public let attemptsNeeded: Int   // 0 once the early threshold is met
    public init(id: String, contextLabel: String, attemptsSoFar: Int, attemptsNeeded: Int) {
        self.id = id; self.contextLabel = contextLabel
        self.attemptsSoFar = attemptsSoFar; self.attemptsNeeded = attemptsNeeded
    }
}

/// Secondary, separate from outcome (§5, P5). Never a streak or worth-score.
public struct PlansHonouredSummary: Equatable, Sendable {
    public let followed: Int
    public let partial: Int
    public let preparedTotal: Int
    public let windowLabel: String
    public init(followed: Int, partial: Int, preparedTotal: Int, windowLabel: String) {
        self.followed = followed; self.partial = partial
        self.preparedTotal = preparedTotal; self.windowLabel = windowLabel
    }
}

public struct PersonalPatternsReport: Equatable, Sendable {
    public let findings: [PersonalPatternFinding]
    public let learning: [LearningState]
    public let plansHonoured: PlansHonouredSummary?
    public let observationStart: Date?
    public let observationEnd: Date?
    public let distinctDays: Int
    public let lastUpdated: Date

    public init(findings: [PersonalPatternFinding], learning: [LearningState],
                plansHonoured: PlansHonouredSummary?, observationStart: Date?,
                observationEnd: Date?, distinctDays: Int, lastUpdated: Date) {
        self.findings = findings; self.learning = learning; self.plansHonoured = plansHonoured
        self.observationStart = observationStart; self.observationEnd = observationEnd
        self.distinctDays = distinctDays; self.lastUpdated = lastUpdated
    }

    public static let empty = PersonalPatternsReport(findings: [], learning: [], plansHonoured: nil,
                                                     observationStart: nil, observationEnd: nil,
                                                     distinctDays: 0, lastUpdated: .distantPast)
}

/// Conservative, configurable thresholds (§4). Frozen defaults; Agent A tunes against
/// seeded data if needed and documents any change.
public struct PersonalPatternsConfig: Equatable, Sendable {
    public let bucketHours: Int
    public let minAttemptsEarly: Int
    public let minAttemptsModerate: Int
    public let minDistinctDaysEarly: Int
    public let minDistinctDaysModerate: Int
    public let minComparisonSamplesPerArm: Int
    public let recencyWindowDays: Int
    public let minRecencyAttempts: Int
    public let tieMargin: Double

    public init(bucketHours: Int = 2,
                minAttemptsEarly: Int = 3,
                minAttemptsModerate: Int = 6,
                minDistinctDaysEarly: Int = 2,
                minDistinctDaysModerate: Int = 3,
                minComparisonSamplesPerArm: Int = 3,
                recencyWindowDays: Int = 14,
                minRecencyAttempts: Int = 4,
                tieMargin: Double = 0.15) {
        self.bucketHours = bucketHours
        self.minAttemptsEarly = minAttemptsEarly
        self.minAttemptsModerate = minAttemptsModerate
        self.minDistinctDaysEarly = minDistinctDaysEarly
        self.minDistinctDaysModerate = minDistinctDaysModerate
        self.minComparisonSamplesPerArm = minComparisonSamplesPerArm
        self.recencyWindowDays = recencyWindowDays
        self.minRecencyAttempts = minRecencyAttempts
        self.tieMargin = tieMargin
    }
    public static let `default` = PersonalPatternsConfig()
}

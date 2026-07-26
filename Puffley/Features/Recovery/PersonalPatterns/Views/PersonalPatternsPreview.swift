#if DEBUG
import Foundation

/// Hand-built Personal Patterns fixtures for SwiftUI previews and the UI
/// regression tests (personal-patterns contract §8). DEBUG-only; never shipped.
///
/// These are illustrative read models with plausible counts — they are NOT
/// produced by `PersonalPatternsEngine`, so they exercise the VIEWS in isolation
/// (the engine's own correctness is proven by the domain tests). Every overview
/// string is the deterministic `PersonalPatternsCopy.overview(_:)` for its report,
/// so previews show exactly the fail-closed wording the screen renders offline.
enum PersonalPatternsPreview {

    // Fixed reference dates so nothing reads `Date()`.
    private static let start = Date(timeIntervalSince1970: 1_720_000_000) // ~2024-07-03
    private static let end = Date(timeIntervalSince1970: 1_721_200_000)   // ~2024-07-17
    static let updated = Date(timeIntervalSince1970: 1_721_200_500)

    // MARK: Findings

    static let moderateFinding = PersonalPatternFinding(
        id: "contextIntervention|after-work|delay:5",
        kind: .contextIntervention,
        contextLabel: "after-work",
        interventionLabel: "a five-minute pause",
        passedCount: 6, totalCount: 9, distinctDays: 8,
        observationStart: start, observationEnd: end,
        confidence: .moderate)

    static let earlyFinding = PersonalPatternFinding(
        id: "contextIntervention|social|tiny:step-away",
        kind: .contextIntervention,
        contextLabel: "social",
        interventionLabel: "stepping away",
        passedCount: 3, totalCount: 4, distinctDays: 3,
        observationStart: start, observationEnd: end,
        confidence: .early)

    static let hardestFinding = PersonalPatternFinding(
        id: "hardestContext|work-related|",
        kind: .hardestContext,
        contextLabel: "work-related",
        interventionLabel: nil,
        passedCount: 2, totalCount: 7, distinctDays: 5,
        observationStart: start, observationEnd: end,
        confidence: .early)

    static let comparisonFinding = PersonalPatternFinding(
        id: "preparedComparison|evening|",
        kind: .preparedComparison,
        contextLabel: "evening",
        interventionLabel: nil,
        passedCount: 5, totalCount: 8, distinctDays: 6,
        observationStart: start, observationEnd: end,
        confidence: .moderate,
        comparison: PatternComparison(
            aLabel: "prepared evening moments", aPassed: 5, aTotal: 8,
            bLabel: "unprepared ones", bPassed: 3, bTotal: 7))

    // MARK: Learning / plans-honoured

    static let learning = LearningState(
        id: "learning|after-work", contextLabel: "after-work",
        attemptsSoFar: 1, attemptsNeeded: 2)

    static let plansHonoured = PlansHonouredSummary(
        followed: 8, partial: 1, preparedTotal: 10, windowLabel: "this week")

    // MARK: Reports

    /// A moderate finding plus an early finding — the fullest common state.
    static let moderateReport = report(findings: [moderateFinding, earlyFinding])

    /// A single early finding — just crossed the threshold.
    static let earlyReport = report(findings: [earlyFinding])

    /// Cold start: no findings yet, one context making progress (P4).
    static let coldStartReport = report(learning: [learning])

    /// A finding with the secondary plans-honoured line beneath it (§5).
    static let plansHonouredReport = report(findings: [moderateFinding], plansHonoured: plansHonoured)

    /// The fully-empty state — the gentle "still learning" screen.
    static let emptyReport = PersonalPatternsReport.empty

    // MARK: Builders

    static func report(findings: [PersonalPatternFinding] = [],
                       learning: [LearningState] = [],
                       plansHonoured: PlansHonouredSummary? = nil) -> PersonalPatternsReport {
        PersonalPatternsReport(
            findings: findings, learning: learning, plansHonoured: plansHonoured,
            observationStart: findings.isEmpty && learning.isEmpty ? nil : start,
            observationEnd: findings.isEmpty && learning.isEmpty ? nil : end,
            distinctDays: 8, lastUpdated: updated)
    }

    /// A preview state parked with `report` and its deterministic overview.
    @MainActor
    static func state(_ report: PersonalPatternsReport) -> PersonalPatternsState {
        PersonalPatternsState.preview(report, overview: PersonalPatternsCopy.overview(report))
    }
}
#endif

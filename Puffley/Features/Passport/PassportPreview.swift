#if DEBUG
import Foundation

/// Hand-built Recovery Passport fixtures for SwiftUI previews and the UI regression
/// tests, following `PersonalPatternsPreview`'s convention. DEBUG-only; never shipped.
///
/// Every fixture runs the **real** `PassportBuilder` over hand-built domain inputs
/// rather than hand-writing a `PassportSnapshot`. That way a preview can never show a
/// pass the builder would not actually produce — including the fact-count and
/// empty-state rules, which are the whole point of the feature.
enum PassportPreview {

    /// Fixed reference dates so nothing reads `Date()`.
    static let now = Date(timeIntervalSince1970: 1_721_200_000)          // ~2024-07-17
    static let firstLogged = Date(timeIntervalSince1970: 1_719_130_000)  // ~24 days earlier
    private static let observationStart = Date(timeIntervalSince1970: 1_720_000_000)

    static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }

    // MARK: Domain inputs

    /// A week with logged days — `percentBelow` non-nil is the builder's gate for
    /// showing a daily level at all.
    static let populatedBaseline = BaselineComparison(
        baseline: 20, recentAverage: 12, percentBelow: 40, isEstimate: false)

    /// A fresh install: no logged days this week, so `percentBelow` is nil and the
    /// daily-level fact must not appear.
    static let emptyBaseline = BaselineComparison(
        baseline: 0, recentAverage: 0, percentBelow: nil, isEstimate: false)

    static let interventionFinding = PersonalPatternFinding(
        id: "contextIntervention|work|delay:5",
        kind: .contextIntervention,
        contextLabel: "work",
        interventionLabel: "a five-minute pause",
        passedCount: 6, totalCount: 9, distinctDays: 8,
        observationStart: observationStart, observationEnd: now,
        confidence: .moderate)

    static let hardestFinding = PersonalPatternFinding(
        id: "hardestContext|evening|",
        kind: .hardestContext,
        contextLabel: "evening",
        interventionLabel: nil,
        passedCount: 2, totalCount: 7, distinctDays: 5,
        observationStart: observationStart, observationEnd: now,
        confidence: .early)

    /// Four resolved cravings, three passed — enough for the early-days fact, not
    /// enough for the patterns engine to have earned a finding.
    static let someCravings: [Craving] = [
        craving(minutesAgo: 60, outcome: .resisted),
        craving(minutesAgo: 400, outcome: .resisted),
        craving(minutesAgo: 900, outcome: .gaveIn),
        craving(minutesAgo: 2_000, outcome: .resisted),
        craving(minutesAgo: 3_000, outcome: nil),   // abandoned — must not be counted
    ]

    // MARK: Snapshots

    /// The fullest common pass: level + what you lean on + hardest moments, with a
    /// reading waiting behind disclosure.
    static let full = PassportBuilder.snapshot(
        goal: RecoveryGoal(mode: .gradualReduction),
        progress: report(baseline: populatedBaseline),
        cravings: someCravings,
        patterns: patterns(findings: [interventionFinding, hardestFinding]),
        firstLoggedDay: firstLogged,
        reading: "Your harder moments have tended to cluster after work rather than "
            + "at any particular time of day.",
        now: now, calendar: calendar)

    /// Early days: puffs logged and a few cravings recorded, but no findings yet. Two
    /// facts, and the pass is simply shorter — no placeholder row.
    static let earlyDays = PassportBuilder.snapshot(
        goal: RecoveryGoal(mode: .gradualReduction),
        progress: report(baseline: populatedBaseline),
        cravings: someCravings,
        patterns: .empty,
        firstLoggedDay: firstLogged,
        now: now, calendar: calendar)

    /// A quit-by-date goal, so the headline is a countdown.
    static let quitByDate = PassportBuilder.snapshot(
        goal: RecoveryGoal(mode: .zeroByDate,
                           targetDate: calendar.date(byAdding: .day, value: 18, to: now)),
        progress: report(baseline: populatedBaseline),
        cravings: someCravings,
        patterns: patterns(findings: [interventionFinding]),
        firstLoggedDay: firstLogged,
        now: now, calendar: calendar)

    /// Relapse prevention — the person has already stopped.
    static let stayingOff = PassportBuilder.snapshot(
        goal: RecoveryGoal(mode: .relapsePrevention, targetDate: firstLogged),
        progress: report(baseline: populatedBaseline),
        cravings: someCravings,
        patterns: patterns(findings: [hardestFinding]),
        firstLoggedDay: firstLogged,
        now: now, calendar: calendar)

    /// A brand-new user: nothing logged, nothing recorded. ONE dignified sentence.
    static let empty = PassportBuilder.snapshot(
        goal: nil,
        progress: report(baseline: emptyBaseline, days: []),
        cravings: [],
        patterns: .empty,
        firstLoggedDay: nil,
        // Supplied deliberately: the builder must drop a reading that has no facts
        // to read, so this must NOT appear.
        reading: "A reading with nothing to read.",
        now: now, calendar: calendar)

    // MARK: Builders

    static func craving(minutesAgo: Int, outcome: CravingOutcome?) -> Craving {
        let started = now.addingTimeInterval(TimeInterval(-minutesAgo * 60))
        return Craving(timestamp: started, delayMinutes: 5, startedAt: started,
                       endedAt: started.addingTimeInterval(300), outcome: outcome)
    }

    static func report(baseline: BaselineComparison, days: [ProgressDay]? = nil) -> ProgressReport {
        let resolvedDays = days ?? loggedDays
        return ProgressReport(
            days: resolvedDays,
            weeklyChange: resolvedDays.isEmpty ? .notEnoughHistory : .noPriorData,
            baseline: baseline,
            trend: .insufficient,
            hasEnoughForChart: resolvedDays.count >= 2,
            containsEstimates: false,
            accessibilitySummary: "")
    }

    /// Seven logged days at a steady level — enough for the report to be well-formed.
    /// The Passport reads only `baseline`, so the exact counts are incidental.
    static let loggedDays: [ProgressDay] = (0..<7).map { offset in
        let day = calendar.startOfDay(for: now.addingTimeInterval(TimeInterval(-offset * 86_400)))
        return ProgressDay(id: day, date: day, hasAnyEntries: true,
                           actual: 12, target: 15, containsEstimates: false)
    }

    static func patterns(findings: [PersonalPatternFinding]) -> PersonalPatternsReport {
        PersonalPatternsReport(
            findings: findings, learning: [], plansHonoured: nil,
            observationStart: observationStart, observationEnd: now,
            distinctDays: 8, lastUpdated: now)
    }
}
#endif

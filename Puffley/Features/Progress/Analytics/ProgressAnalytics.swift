import Foundation

/// Pure derivation of `ProgressReport` from the raw stores' contents.
/// No `Date()`, no SwiftData/SwiftUI import (rule 8, integration gate #2)
/// — every date this needs comes in as `now`, and callers pass an explicit
/// `calendar` so day boundaries are testable under any timezone. Reads
/// `entries`/`records` only; mutates neither (rule 5).
public enum ProgressAnalytics {

    /// Builds the window `[now-(windowDays-1) ... now]` oldest → newest.
    /// Each day is a **gap** (`hasAnyEntries == false`) unless at least one
    /// `PuffEntry` timestamps into it (rule 1) — a gap is excluded from
    /// every total below, never treated as a logged zero. Target per day is
    /// `TaperCurve.resolveTarget`, which honours a persisted
    /// `DailyTargetRecord` override and otherwise falls back to the curve
    /// (rule 5 — historical targets are never recomputed).
    public static func report(entries: [PuffEntry],
                              records: [DailyTargetRecord],
                              plan: TaperPlan,
                              now: Date,
                              windowDays: Int = 14,
                              calendar: Calendar = .current) -> ProgressReport {
        let today = calendar.startOfDay(for: now)
        var days: [ProgressDay] = []
        days.reserveCapacity(max(0, windowDays))
        for offset in stride(from: windowDays - 1, through: 0, by: -1) {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let dayEntries = entries.filter { calendar.startOfDay(for: $0.timestamp) == date }
            let hasAnyEntries = !dayEntries.isEmpty
            let actual = dayEntries.reduce(0) { $0 + $1.count }
            let target = TaperCurve.resolveTarget(on: date, plan: plan, records: records, calendar: calendar)
            days.append(ProgressDay(id: date, date: date, hasAnyEntries: hasAnyEntries, actual: actual,
                                    target: target, containsEstimates: dayEntries.contains { $0.isEstimate }))
        }

        // Rule 2: only logged days ever feed a total. Gaps contribute
        // nothing to either week, the baseline average, or the trend split.
        let logged = days.filter { $0.hasAnyEntries }
        let windowContainsEstimates = days.contains { $0.containsEstimates }

        // "Last 7 vs prior 7" is counted in logged-day order, not calendar
        // order — a gap never lets a day quietly cross the week boundary.
        let thisWeek = Array(logged.suffix(7))
        let priorWeek = Array(logged.dropLast(7).suffix(7))
        let thisTotal = thisWeek.reduce(0) { $0 + $1.actual }
        let priorTotal = priorWeek.reduce(0) { $0 + $1.actual }

        let weeklyChange: WeeklyChange
        if priorWeek.count < 7 {
            // Rule 3: fewer than 7 days of *prior* logged history — never a
            // fabricated 0% or a percentage computed from a partial week.
            weeklyChange = .notEnoughHistory
        } else if priorTotal == 0 {
            // Rule 3: a real prior week that totalled zero puffs — copy,
            // never inf/NaN/a percentage.
            weeklyChange = .noPriorData
        } else {
            let percent = roundedInt((Double(thisTotal) - Double(priorTotal)) / Double(priorTotal) * 100)
            // Rule 4: honest about which week the percentage came from —
            // an estimate in *either* week taints this number specifically.
            let isEstimate = (thisWeek + priorWeek).contains { $0.containsEstimates }
            weeklyChange = .change(percent: percent, isEstimate: isEstimate)
        }

        let baseline = roundedInt(plan.anchorValue)
        let recentAverage = thisWeek.isEmpty ? 0 : roundedInt(Double(thisTotal) / Double(thisWeek.count))
        let percentBelow: Int?
        if thisWeek.isEmpty || baseline == 0 {
            percentBelow = nil
        } else {
            percentBelow = roundedInt((Double(baseline) - Double(recentAverage)) / Double(baseline) * 100)
        }
        let baselineComparison = BaselineComparison(
            baseline: baseline,
            recentAverage: recentAverage,
            percentBelow: percentBelow,
            isEstimate: thisWeek.contains { $0.containsEstimates }
        )

        let trend = classifyTrend(logged: logged)

        return ProgressReport(
            days: days,
            weeklyChange: weeklyChange,
            baseline: baselineComparison,
            trend: trend,
            hasEnoughForChart: logged.count >= 2,
            containsEstimates: windowContainsEstimates,
            accessibilitySummary: accessibilitySummary(logged: logged, trend: trend, weeklyChange: weeklyChange)
        )
    }

    /// First-half vs second-half mean of logged days, oldest → newest, so
    /// "later" is literally "closer to today" — improving means the recent
    /// half smokes less than the earlier half. A half-puff tolerance keeps
    /// integer rounding noise from flipping a truly flat window into
    /// `.improving`/`.worsening`.
    private static func classifyTrend(logged: [ProgressDay]) -> ProgressTrend {
        guard logged.count >= 4 else { return .insufficient }
        let mid = logged.count / 2
        let firstHalf = logged.prefix(mid)
        let secondHalf = logged.suffix(logged.count - mid)
        let firstMean = Double(firstHalf.reduce(0) { $0 + $1.actual }) / Double(firstHalf.count)
        let secondMean = Double(secondHalf.reduce(0) { $0 + $1.actual }) / Double(secondHalf.count)
        let tolerance = 0.5
        if secondMean < firstMean - tolerance { return .improving }
        if secondMean > firstMean + tolerance { return .worsening }
        return .flat
    }

    /// One colour-free, truthful sentence per state — including empty,
    /// where it must describe the absence of data rather than fabricate a
    /// number (rule 4, contract accessibility requirement).
    private static func accessibilitySummary(logged: [ProgressDay], trend: ProgressTrend,
                                              weeklyChange: WeeklyChange) -> String {
        let direction: String
        switch trend {
        case .improving: direction = "Your use is trending down."
        case .worsening: direction = "Your use is trending up."
        case .flat: direction = "Your use is holding steady."
        case .insufficient: direction = "Not enough data yet to show a trend."
        }

        let weeklyClause: String
        switch weeklyChange {
        case .notEnoughHistory:
            weeklyClause = "Not enough history yet."
        case .noPriorData:
            weeklyClause = "No puffs logged last week."
        case .change(let percent, let isEstimate):
            let estimateNote = isEstimate ? " (based on an estimated entry)" : ""
            if percent == 0 {
                weeklyClause = "About the same as last week\(estimateNote)."
            } else {
                let word = percent < 0 ? "fewer" : "more"
                weeklyClause = "About \(abs(percent))% \(word) than last week\(estimateNote)."
            }
        }

        // Most recent LOGGED day — a trailing gap must not suppress this
        // clause, but it must never claim a gap's non-existent count.
        let latestClause: String
        if let latest = logged.last {
            latestClause = "Latest logged day: \(latest.actual) of a target of \(latest.target)."
        } else {
            latestClause = "No puffs logged in this window yet."
        }

        return [direction, weeklyClause, latestClause].joined(separator: " ")
    }

    private static func roundedInt(_ value: Double) -> Int {
        Int(value.rounded(.toNearestOrAwayFromZero))
    }
}

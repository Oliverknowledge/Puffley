import Foundation

/// One day's slice of the Progress window. `hasAnyEntries == false` is a
/// **gap** — the day was never opened, not a day the user vaped zero times
/// (R-3b). `actual` is `0` in that case only because the type requires a
/// value; callers must gate on `hasAnyEntries`, never read `actual == 0` as
/// "logged zero" (rule 1).
public struct ProgressDay: Identifiable, Equatable, Sendable {
    public let id: Date            // startOfDay (also the ordering key)
    public let date: Date          // startOfDay
    public let hasAnyEntries: Bool // false = gap; true = a logged day
    public let actual: Int         // 0 when hasAnyEntries == false; real count otherwise
    public let target: Int         // resolveTarget for the day (historical, preserved)
    public let containsEstimates: Bool
    public var isUnderTarget: Bool { hasAnyEntries && actual < target }

    public init(id: Date, date: Date, hasAnyEntries: Bool, actual: Int, target: Int, containsEstimates: Bool) {
        self.id = id
        self.date = date
        self.hasAnyEntries = hasAnyEntries
        self.actual = actual
        self.target = target
        self.containsEstimates = containsEstimates
    }
}

/// The weekly-change card's data state. `.change` is only reachable once
/// there are 7 days of *prior* logged history and that prior week's total
/// is nonzero — see rule 3.
public enum WeeklyChange: Equatable, Sendable {
    case notEnoughHistory          // < 7 days of prior data
    case noPriorData               // lastWeekTotal == 0
    case change(percent: Int, isEstimate: Bool)   // signed; negative = fewer than last week
}

/// "About N% below your starting point." `percentBelow` is `nil` — never a
/// fabricated 0 — whenever this week has no logged days to average.
public struct BaselineComparison: Equatable, Sendable {
    public let baseline: Int
    public let recentAverage: Int  // mean actual over this week's logged days
    public let percentBelow: Int?  // nil when insufficient logged data; else signed (positive = below baseline)
    public let isEstimate: Bool

    public init(baseline: Int, recentAverage: Int, percentBelow: Int?, isEstimate: Bool) {
        self.baseline = baseline
        self.recentAverage = recentAverage
        self.percentBelow = percentBelow
        self.isEstimate = isEstimate
    }
}

public enum ProgressTrend: Equatable, Sendable { case improving, flat, worsening, insufficient }

/// The full Progress screen data state, derived fresh on every read by
/// `ProgressAnalytics.report` — nothing here is a stored aggregate (plan
/// §"Added by this plan", `DayRecord → DaySummary`).
public struct ProgressReport: Equatable, Sendable {
    public let days: [ProgressDay]         // ordered oldest → newest; the window
    public let weeklyChange: WeeklyChange
    public let baseline: BaselineComparison
    public let trend: ProgressTrend
    public let hasEnoughForChart: Bool     // >= 2 logged days
    public let containsEstimates: Bool
    public let accessibilitySummary: String  // one colour-free sentence: direction + key numbers

    public init(days: [ProgressDay], weeklyChange: WeeklyChange, baseline: BaselineComparison,
                trend: ProgressTrend, hasEnoughForChart: Bool, containsEstimates: Bool,
                accessibilitySummary: String) {
        self.days = days
        self.weeklyChange = weeklyChange
        self.baseline = baseline
        self.trend = trend
        self.hasEnoughForChart = hasEnoughForChart
        self.containsEstimates = containsEstimates
        self.accessibilitySummary = accessibilitySummary
    }
}

/// The eight data states `ProgressState.preview(_:)` must render without
/// persistence — Agent A builds and previews the whole screen against these.
public enum ProgressScenario: Sendable {
    case empty, sparse, normal, improving, flat, worsening, previousWeekZero, largeCounts
}

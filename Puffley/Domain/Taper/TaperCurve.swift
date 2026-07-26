import Foundation

/// Pure functions over `TaperPlan`. No captured `Date()` — every date this
/// module needs comes in as an argument, so results are deterministic and
/// testable without a clock.
public enum TaperCurve {

    /// `max(floorTarget, roundHalfUp(anchorValue * pow(1 - r, daysSinceAnchor / 7)))`.
    ///
    /// `daysSinceAnchor` is whole calendar days between `plan.anchorDate`
    /// and `date`, at local midnight. It is clamped at `max(0, …)` as a
    /// defensive assertion only — because `anchorDate` is the onboarding
    /// day itself, `daysSinceAnchor(onboardingDay) == 0` already, so the
    /// clamp is never the thing making day 0 equal the baseline.
    public static func curveTarget(on date: Date, plan: TaperPlan, calendar: Calendar = .current) -> Int {
        let startOfAnchor = calendar.startOfDay(for: plan.anchorDate)
        let startOfDate = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: startOfAnchor, to: startOfDate).day ?? 0
        let daysSinceAnchor = max(0, days)

        let rawTarget = plan.anchorValue * pow(1 - plan.weeklyReductionRate, Double(daysSinceAnchor) / 7.0)
        let roundedHalfUp = Int(rawTarget.rounded(.toNearestOrAwayFromZero))
        return max(plan.floorTarget, roundedHalfUp)
    }

    /// `round(baseline * pow(1 - r, 4))` — the only forward-looking number
    /// the app shows, used by the Pace screen's live preview.
    public static func fourWeekPreview(baseline: Int, pace: TaperPace) -> Int {
        let raw = Double(baseline) * pow(1 - pace.weeklyReductionRate, 4)
        return Int(raw.rounded(.toNearestOrAwayFromZero))
    }
}

import Foundation

/// Adjust-baseline domain (contract §6). Changing the baseline is an anchor
/// rewrite that affects **future targets only**: it re-anchors to tomorrow and
/// never touches any already-rendered target for a day ≤ today (those live as
/// persisted `DailyTargetRecord`s and are preserved). Pace and floor are kept.
public enum AdjustBaseline {

    /// The revised plan to persist via `OnboardingStore.updatePlan`. Anchor
    /// moves to the start of tomorrow with the new baseline; rate and floor are
    /// unchanged, so historical days keep resolving from their persisted records.
    public static func revisedPlan(current: TaperPlan, newBaseline: Int,
                                   now: Date, calendar: Calendar = .current) -> TaperPlan {
        let tomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        return TaperPlan(anchorValue: Double(newBaseline),
                         anchorDate: tomorrow,
                         weeklyReductionRate: current.weeklyReductionRate,
                         floorTarget: current.floorTarget)
    }

    /// Before/after preview for the confirmation UI: today's target under the
    /// current plan (unchanged by the adjustment) vs the first target the new
    /// baseline produces (tomorrow).
    public static func preview(current: TaperPlan, newBaseline: Int,
                               now: Date, calendar: Calendar = .current) -> (todayTarget: Int, tomorrowNewTarget: Int) {
        let today = TaperCurve.curveTarget(on: now, plan: current, calendar: calendar)
        let revised = revisedPlan(current: current, newBaseline: newBaseline, now: now, calendar: calendar)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let tomorrowNew = TaperCurve.curveTarget(on: tomorrow, plan: revised, calendar: calendar)
        return (today, tomorrowNew)
    }
}

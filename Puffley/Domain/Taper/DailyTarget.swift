import Foundation

/// How a day's target came to be. `.onboarding` is reserved for the
/// baseline itself — no `DailyTargetRecord` is persisted with this source
/// in Phase 4; it exists so a future "Adjust baseline" write path has a
/// place to land without a new case. `.curveMaterialised` is the
/// materialisation rule (a); `.reflectionConfirm`/`.reflectionOverride`
/// are the two reflection outcomes; `.behaviouralReanchor` is the one
/// anchor-writing path this phase.
public enum DailyTargetSource: String, Codable, Sendable {
    case onboarding, curveMaterialised, reflectionConfirm, reflectionOverride, behaviouralReanchor
}

/// A persisted target for one calendar day. `date` is always normalised to
/// `startOfDay` by the store before it is written — see `DailyTargetStore`.
public struct DailyTargetRecord: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let value: Int
    public let source: DailyTargetSource

    public init(id: UUID = UUID(), date: Date, value: Int, source: DailyTargetSource) {
        self.id = id
        self.date = date
        self.value = value
        self.source = source
    }
}

extension TaperCurve {
    /// Named alias for `curveTarget` — the ONLY source the reflection
    /// field prefills from (R-1c, integration gate #2). Existing solely so
    /// the prefill decision has a testable identity independent of
    /// `curveTarget`'s other callers.
    public static func reflectionPrefill(for date: Date, plan: TaperPlan, calendar: Calendar = .current) -> Int {
        curveTarget(on: date, plan: plan, calendar: calendar)
    }

    /// Rule 3: the persisted record for the day wins if one exists, otherwise
    /// the curve. A day *before* `plan.anchorDate` with no record is a normal,
    /// reachable query — the Progress screen's trailing window includes days
    /// before a brand-new user's anchor (which is today) — and `curveTarget`
    /// handles it by clamping `daysSinceAnchor` at 0, returning the day-0
    /// baseline. (An earlier `assert(day >= anchorDay)` here was a mistaken
    /// guard: it only ever fired on this legitimate pre-anchor path, trapping
    /// debug builds, and never actually caught the materialisation gap it
    /// claimed to — a day *≥* anchor missing its record passes the assert and
    /// falls through here too.)
    public static func resolveTarget(on date: Date, plan: TaperPlan,
                                     records: [DailyTargetRecord], calendar: Calendar = .current) -> Int {
        let day = calendar.startOfDay(for: date)
        if let match = records.first(where: { calendar.startOfDay(for: $0.date) == day }) {
            return match.value
        }
        return curveTarget(on: date, plan: plan, calendar: calendar)
    }
}

extension TaperPlan {
    /// Immutable-update helper for the one anchor writer this phase:
    /// accepting the behavioural re-anchor offer. Rate and floor are
    /// untouched — pace is a separate decision from where the curve resets.
    public func withAnchor(value: Double, date: Date) -> TaperPlan {
        TaperPlan(anchorValue: value, anchorDate: date,
                  weeklyReductionRate: weeklyReductionRate, floorTarget: floorTarget)
    }
}

public enum ReflectionMath {
    /// Median of the given daily actuals. Even counts average the two
    /// middle values (integer division truncates toward zero); an empty
    /// window returns 0, which callers must not use directly as an anchor
    /// — `ReflectionState` clamps the suggested anchor at `floorTarget`.
    public static func median7(dailyActuals: [Int]) -> Int {
        guard !dailyActuals.isEmpty else { return 0 }
        let sorted = dailyActuals.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    /// True iff `actual > target` on at least 5 of the entries given. The
    /// caller is responsible for supplying exactly the trailing-7-calendar-
    /// day window (not the last 7 *logged* days) — this function only
    /// counts whatever it is handed, so a caller with fewer than 7 days of
    /// plan history (a new user) naturally cannot reach 5 qualifying days.
    public static func shouldOfferReanchor(trailing7: [(actual: Int, target: Int)]) -> Bool {
        trailing7.filter { $0.actual > $0.target }.count >= 5
    }
}

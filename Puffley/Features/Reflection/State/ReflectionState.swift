import Foundation

/// The behavioural re-anchor offer, surfaced only when the trailing-7-day
/// condition holds. Surfacing it changes nothing; only `acceptReanchor()` does.
public struct ReanchorOffer: Equatable, Sendable {
    public let suggestedAnchor: Int
    public init(suggestedAnchor: Int) { self.suggestedAnchor = suggestedAnchor }
}

/// Drives the Reflection screen. Owns no UI.
///
/// Option A (R-1c, iteration 3): a reflection submission NEVER writes
/// `anchorValue`/`anchorDate`, in either direction — `submit()` persists
/// only tomorrow's `DailyTargetRecord`. The ONE anchor writer this phase is
/// `acceptReanchor()`, and it requires explicit consent: surfacing the
/// offer via `reanchorOffer` changes nothing on its own.
@MainActor
@Observable
public final class ReflectionState {

    private var plan: TaperPlan
    private let puffStore: PuffStore
    private let targetStore: DailyTargetStore
    private let planStore: OnboardingStore
    private let clock: () -> Date
    private let calendar: Calendar

    /// Set by `declineReanchor()`; suppresses the offer for 7 calendar days
    /// from the moment of decline. In-memory, scoped to this instance's
    /// lifetime — the frozen contract gives this phase no persistent
    /// surface for suppression state (flagged in the reflection domain
    /// report as a contract ambiguity, not resolved unilaterally here).
    private var suppressedUntil: Date?

    public private(set) var todayCount: Int = 0
    public private(set) var todayTarget: Int = 0
    public private(set) var todayContainsEstimates: Bool = false
    public var tomorrowTarget: Int = 0
    public private(set) var alreadyReflectedToday: Bool = false
    public private(set) var reanchorOffer: ReanchorOffer?

    public init(plan: TaperPlan,
                puffStore: PuffStore,
                targetStore: DailyTargetStore,
                planStore: OnboardingStore,
                clock: @escaping () -> Date = Date.init,
                calendar: Calendar = .current) {
        self.plan = plan
        self.puffStore = puffStore
        self.targetStore = targetStore
        self.planStore = planStore
        self.clock = clock
        self.calendar = calendar
        // Guarantees a record for today exists — materialised under `plan`
        // exactly as handed in, before anything (including a later
        // `acceptReanchor()`) can move `plan.anchorDate` forward. Must
        // happen here, once, rather than inside `recompute()` — see that
        // method's comment on `todayTarget`.
        try? targetStore.materialise(on: clock(), plan: plan, calendar: calendar)
        recompute()
    }

    private func recompute() {
        let now = clock()
        let entries = (try? puffStore.entries(onDayOf: now, calendar: calendar)) ?? []
        todayCount = entries.reduce(0) { $0 + $1.count }
        todayContainsEstimates = entries.contains { $0.isEstimate }
        // Read-only — `init` (below) already guaranteed a record for today
        // exists, materialised under the plan as it stood at construction,
        // before any anchor move. This must stay read-only: after
        // `acceptReanchor()`, `plan.anchorDate` may already be tomorrow, so
        // materialising *here*, under the now-moved plan, would write today
        // under a forward-dated anchor — exactly the S8 defect the
        // materialisation rule exists to prevent.
        let records = (try? targetStore.records()) ?? []
        todayTarget = TaperCurve.resolveTarget(on: now, plan: plan, records: records, calendar: calendar)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        tomorrowTarget = TaperCurve.reflectionPrefill(for: tomorrow, plan: plan, calendar: calendar)
        alreadyReflectedToday = (try? targetStore.reflectionDone(onDayOf: now, calendar: calendar)) ?? false
        reanchorOffer = suppressed(at: now) ? nil : detectReanchorOffer(now: now, records: records)
    }

    private func suppressed(at now: Date) -> Bool {
        guard let until = suppressedUntil else { return false }
        return now < until
    }

    /// The behavioural trigger (R-1c): `actual > resolveTarget` on >= 5 of
    /// the trailing 7 CALENDAR days (not the last 7 logged days). Days
    /// before `plan.anchorDate` are excluded rather than resolved — a new
    /// user with < 7 days of plan history supplies fewer than 7 entries,
    /// which `shouldOfferReanchor`'s `>= 5` naturally can't satisfy, so the
    /// offer correctly never fires purely from a short history.
    private func detectReanchorOffer(now: Date, records: [DailyTargetRecord]) -> ReanchorOffer? {
        let anchorDay = calendar.startOfDay(for: plan.anchorDate)
        var window: [(actual: Int, target: Int)] = []
        var actuals: [Int] = []
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
            let startOfDay = calendar.startOfDay(for: day)
            guard startOfDay >= anchorDay else { continue }
            let entries = (try? puffStore.entries(onDayOf: day, calendar: calendar)) ?? []
            let actual = entries.reduce(0) { $0 + $1.count }
            let target = TaperCurve.resolveTarget(on: day, plan: plan, records: records, calendar: calendar)
            window.append((actual: actual, target: target))
            actuals.append(actual)
        }
        guard ReflectionMath.shouldOfferReanchor(trailing7: window) else { return nil }
        let median = ReflectionMath.median7(dailyActuals: actuals)
        return ReanchorOffer(suggestedAnchor: max(plan.floorTarget, median))
    }

    /// Persists tomorrow's `DailyTargetRecord`. NEVER moves the anchor
    /// (Option A) — for every `T` below, equal to, or above the curve,
    /// `plan.anchorValue`/`anchorDate` are untouched by this call.
    public func submit() throws {
        let now = clock()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let target = max(plan.floorTarget, tomorrowTarget)
        let curve = TaperCurve.curveTarget(on: tomorrow, plan: plan, calendar: calendar)
        let source: DailyTargetSource = target == curve ? .reflectionConfirm : .reflectionOverride
        try targetStore.upsert(
            DailyTargetRecord(date: calendar.startOfDay(for: tomorrow), value: target, source: source),
            calendar: calendar
        )
        recompute()
    }

    /// The ONLY anchor writer in Phase 4. Requires explicit user consent —
    /// there is no implicit-accept path anywhere in this type.
    public func acceptReanchor() throws {
        guard let offer = reanchorOffer else { return }
        let now = clock()
        let tomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        plan = plan.withAnchor(value: Double(offer.suggestedAnchor), date: tomorrow)
        try planStore.updatePlan(plan)
        try targetStore.upsert(
            DailyTargetRecord(date: tomorrow, value: offer.suggestedAnchor, source: .behaviouralReanchor),
            calendar: calendar
        )
        suppressedUntil = nil
        recompute()
    }

    /// No plan-state change. Suppresses the offer for 7 calendar days so a
    /// declined offer doesn't reappear the moment the screen is revisited.
    public func declineReanchor() {
        suppressedUntil = calendar.date(byAdding: .day, value: 7, to: clock())
        reanchorOffer = nil
    }

    public static func preview(todayCount: Int = 8, todayTarget: Int = 12,
                               offer: Bool = false, alreadyReflected: Bool = false) -> ReflectionState {
        let plan = TaperPlan(anchorValue: Double(todayTarget),
                             anchorDate: Calendar.current.startOfDay(for: Date()),
                             weeklyReductionRate: TaperPace.standard.weeklyReductionRate, floorTarget: 1)
        let puff = InMemoryPuffStore()
        if todayCount > 0 {
            try? puff.append(PuffEntry(timestamp: Date(), count: todayCount, isEstimate: false))
        }
        let state = ReflectionState(plan: plan, puffStore: puff,
                                    targetStore: InMemoryDailyTargetStore(),
                                    planStore: InMemoryOnboardingStore())
        if offer { state.reanchorOffer = ReanchorOffer(suggestedAnchor: max(1, todayCount)) }
        if alreadyReflected { state.alreadyReflectedToday = true }
        return state
    }
}

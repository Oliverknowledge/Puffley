import Foundation

/// Owns the Progress screen's data. Reads the SAME `PuffStore`/
/// `DailyTargetStore` Today and Reflection use — injected by the
/// orchestrator — so the chart reflects real logged data and reflection
/// overrides. It never writes to either store.
@MainActor
@Observable
public final class ProgressState {

    private let puffStore: PuffStore
    private let targetStore: DailyTargetStore
    private let cravingStore: CravingStore?
    private let plan: TaperPlan
    private let clock: () -> Date
    private let calendar: Calendar

    public private(set) var report: ProgressReport

    /// "Cravings delayed this week" (contract §2). Derived from the injected
    /// `CravingStore` via `CravingMetrics.thisWeek`, refreshed alongside
    /// `report`. `.empty` when no craving store is injected (previews).
    public private(set) var cravingWeek: CravingWeekMetrics = .empty

    /// `cravingStore` is optional and defaulted so previews and every existing
    /// caller keep compiling; the orchestrator passes the real craving store so
    /// the card reflects real logged cravings.
    public init(puffStore: PuffStore, targetStore: DailyTargetStore, plan: TaperPlan,
                cravingStore: CravingStore? = nil,
                clock: @escaping () -> Date = Date.init, calendar: Calendar = .current) {
        self.puffStore = puffStore
        self.targetStore = targetStore
        self.cravingStore = cravingStore
        self.plan = plan
        self.clock = clock
        self.calendar = calendar
        self.report = Self.compute(puffStore: puffStore, targetStore: targetStore,
                                   plan: plan, clock: clock, calendar: calendar)
        self.cravingWeek = Self.computeCravingWeek(cravingStore: cravingStore, clock: clock, calendar: calendar)
    }

    /// Recomputes from the stores. Cheap at a 14-day window (plan §"Added
    /// by this plan" — derived on demand, never a stale stored aggregate).
    public func refresh() {
        report = Self.compute(puffStore: puffStore, targetStore: targetStore,
                              plan: plan, clock: clock, calendar: calendar)
        cravingWeek = Self.computeCravingWeek(cravingStore: cravingStore, clock: clock, calendar: calendar)
    }

    private static func compute(puffStore: PuffStore, targetStore: DailyTargetStore,
                                plan: TaperPlan, clock: () -> Date, calendar: Calendar) -> ProgressReport {
        let entries = (try? puffStore.allEntries()) ?? []
        let records = (try? targetStore.records()) ?? []
        return ProgressAnalytics.report(entries: entries, records: records, plan: plan,
                                        now: clock(), calendar: calendar)
    }

    private static func computeCravingWeek(cravingStore: CravingStore?, clock: () -> Date,
                                           calendar: Calendar) -> CravingWeekMetrics {
        guard let cravingStore, let cravings = try? cravingStore.all() else { return .empty }
        return CravingMetrics.thisWeek(cravings: cravings, now: clock(), calendar: calendar)
    }

    /// No-persistence factory for previews and Agent A's UI states. Builds
    /// a fresh in-memory plan/stores per call, so every scenario is
    /// self-contained and deterministic relative to "now".
    public static func preview(_ scenario: ProgressScenario) -> ProgressState {
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        // anchorDate 13 days back so the 14-day window never runs earlier
        // than the plan's anchor (TaperCurve/resolveTarget assert on that).
        let plan = TaperPlan(anchorValue: 20, anchorDate: cal.date(byAdding: .day, value: -13, to: today)!,
                             weeklyReductionRate: TaperPace.standard.weeklyReductionRate, floorTarget: 1)
        let puff = InMemoryPuffStore()
        func log(_ dayOffset: Int, _ count: Int, estimate: Bool = false) {
            let d = cal.date(byAdding: .day, value: -dayOffset, to: today)!.addingTimeInterval(3600)
            try? puff.append(PuffEntry(timestamp: d, count: count, isEstimate: estimate))
        }
        switch scenario {
        case .empty:
            break
        case .sparse:
            // Exactly 2 logged days — the hasEnoughForChart == true edge.
            log(3, 14); log(1, 12)
        case .normal:
            // A gap in the middle of the window (not just the trailing
            // edge), so the chart demonstrably breaks the line through it.
            for i in 0..<14 where i != 5 { log(i, 12 + (i % 3)) }
        case .improving:
            // Oldest days highest, most recent lowest — later mean < earlier mean.
            for i in 0..<14 { log(i, 6 + i) }
        case .flat:
            for i in 0..<14 { log(i, 13) }
        case .worsening:
            // Most recent days highest, oldest lowest — later mean > earlier mean.
            for i in 0..<14 { log(i, 19 - i) }
        case .previousWeekZero:
            // This week logged normally; the prior 7 days are explicitly
            // logged at zero (a real "didn't vape" entry, not a gap), so
            // priorWeek.count == 7 and priorTotal == 0 — the .noPriorData
            // branch, distinct from .notEnoughHistory.
            for i in 0..<7 { log(i, 12) }
            for i in 7..<14 { log(i, 0) }
        case .largeCounts:
            for i in 0..<14 { log(i, 180 + i, estimate: true) }
        }
        return ProgressState(puffStore: puff, targetStore: InMemoryDailyTargetStore(), plan: plan)
    }
}

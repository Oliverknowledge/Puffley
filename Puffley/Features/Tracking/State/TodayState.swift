import Foundation

/// Drives the Today screen. Owns no UI; recomputes `snapshot` from the
/// store plus the injected `TaperPlan` after every mutation.
///
/// The plan is read-only here — `TodayState` never mutates `TaperPlan`
/// (Option A, settled). Clock and calendar are injected so date decisions
/// are deterministic and testable; there is no bare `Date()` below.
///
/// Phase 4 rewiring: today's target resolves via `DailyTargetStore` +
/// `TaperCurve.resolveTarget` rather than a bare `curveTarget` call, and
/// today's record is materialised (`.curveMaterialised`) the first time
/// this type computes a snapshot for a given day — the materialisation
/// rule (rule 4 / the S8 safety) that keeps a later anchor move from
/// silently rewriting an already-rendered day.
@MainActor
@Observable
public final class TodayState {

    private let store: PuffStore
    private let plan: TaperPlan
    private let targetStore: DailyTargetStore
    private let clock: () -> Date
    private let calendar: Calendar

    /// The most-recently-logged entry this session, if any. Undo removes
    /// exactly this entry and nothing else — never earlier history.
    private var undoID: UUID?

    public private(set) var snapshot: TodaySnapshot

    public init(store: PuffStore,
                plan: TaperPlan,
                targetStore: DailyTargetStore,
                clock: @escaping () -> Date = Date.init,
                calendar: Calendar = .current) {
        self.store = store
        self.plan = plan
        self.targetStore = targetStore
        self.clock = clock
        self.calendar = calendar
        // canUndo starts false: on relaunch nothing has been logged this session yet.
        self.snapshot = Self.compute(store: store, targetStore: targetStore, plan: plan, clock: clock,
                                     calendar: calendar, canUndo: false)
    }

    // MARK: Logging — each call always appends. No debounce, no coalescing,
    // no throttling: two rapid taps always register two puffs.

    public func logSingle() {
        append(PuffEntry(timestamp: clock(), count: 1, isEstimate: false))
    }

    public func logBatch() {
        append(PuffEntry(timestamp: clock(), count: 5, isEstimate: true))
    }

    /// Always an estimate. `timestamp` is clamped to `[startOfToday, now]`
    /// — never future-dated. `count` is coerced to at least 1.
    public func addRetroactive(count: Int, at timestamp: Date) {
        let lower = calendar.startOfDay(for: clock())
        let upper = clock()
        let clamped = min(max(timestamp, lower), upper)
        try? store.append(PuffEntry(timestamp: clamped, count: max(1, count), isEstimate: true))
        // Retroactive entries are not the undo target — only logSingle/logBatch set the pointer.
        undoID = nil
        refresh()
    }

    private func append(_ entry: PuffEntry) {
        try? store.append(entry)
        undoID = entry.id
        refresh()
    }

    // MARK: Undo

    /// No-op if `canUndo == false`. Removes only the entry the pointer
    /// references, then clears the pointer.
    public func undo() {
        guard let id = undoID else { return }
        try? store.remove(id: id)
        undoID = nil
        refresh()
    }

    /// Drops the undo pointer without removing the entry — used by the
    /// UI's 5-second auto-dismiss.
    public func clearUndo() {
        undoID = nil
        refresh()
    }

    // MARK: Refresh

    /// Recomputes `snapshot` against the current `clock()`. Calling this
    /// after a midnight rollover moves entries out of "today" without
    /// requiring a new `TodayState`.
    public func refresh() {
        snapshot = Self.compute(store: store, targetStore: targetStore, plan: plan, clock: clock,
                                calendar: calendar, canUndo: undoID != nil)
    }

    private static func compute(store: PuffStore, targetStore: DailyTargetStore, plan: TaperPlan, clock: () -> Date,
                                calendar: Calendar, canUndo: Bool) -> TodaySnapshot {
        let now = clock()
        let entries = (try? store.entries(onDayOf: now, calendar: calendar)) ?? []
        let count = entries.reduce(0) { $0 + $1.count }
        // Materialise today on first compute — the record this rule (a)
        // requires so a later anchor move can never rewrite this render.
        // Falls back to a bare curve read if the store throws, matching the
        // `try?` fallback style used throughout this type.
        let target = (try? targetStore.materialise(on: now, plan: plan, calendar: calendar))
            ?? TaperCurve.curveTarget(on: now, plan: plan, calendar: calendar)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        // Tomorrow is read-only, never materialised here — only past-or-
        // present days are materialised (rule 4). A persisted record for
        // tomorrow (e.g. from an already-submitted reflection) wins.
        let records = (try? targetStore.records()) ?? []
        let nextTarget = TaperCurve.resolveTarget(on: tomorrow, plan: plan, records: records, calendar: calendar)
        // Order matters: overLimit/atLimit are checked before nearLimit, so
        // nearLimit is reachable only when count is strictly below target.
        let status: TodayStatus =
            count == 0 ? .empty :
            count > target ? .overLimit :
            count == target ? .atLimit :
            (5 * count >= 4 * target) ? .nearLimit : .normal
        return TodaySnapshot(
            count: count, target: target, remaining: target - count, status: status,
            nextTarget: nextTarget, containsEstimates: entries.contains { $0.isEstimate },
            canUndo: canUndo
        )
    }

    /// Preview/test factory — no persistence required. Builds a throwaway
    /// in-memory store and a plan anchored so `curveTarget(today) ==
    /// target`, then seeds a single entry so `count` matches the requested
    /// status.
    public static func preview(status: TodayStatus,
                               count: Int? = nil,
                               target: Int = 20,
                               canUndo: Bool = false) -> TodayState {
        let resolved = count ?? {
            switch status {
            case .empty: 0
            case .normal: max(1, target / 4)
            case .nearLimit: Int((Double(target) * 0.9).rounded())
            case .atLimit: target
            case .overLimit: target + 3
            }
        }()
        let store = InMemoryPuffStore()
        let day = Calendar.current.startOfDay(for: Date()).addingTimeInterval(3600)
        var seededID: UUID?
        if resolved > 0 {
            let entry = PuffEntry(timestamp: day, count: resolved, isEstimate: false)
            try? store.append(entry)
            seededID = entry.id
        }
        let plan = TaperPlan(anchorValue: Double(target),
                             anchorDate: Calendar.current.startOfDay(for: Date()),
                             weeklyReductionRate: TaperPace.standard.weeklyReductionRate, floorTarget: 1)
        let state = TodayState(store: store, plan: plan, targetStore: InMemoryDailyTargetStore())
        if canUndo {
            // Point at the seeded entry when one exists so undo() behaves
            // like the real thing; otherwise a synthetic id (harmless
            // no-op on undo — there is nothing to remove).
            state.undoID = seededID ?? UUID()
            state.refresh()
        }
        return state
    }
}

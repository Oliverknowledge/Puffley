import XCTest
@testable import Puffley

/// THE Phase-4 acceptance criterion (`docs/phase-4-api-contract.md`,
/// integration gate + rules 1/2): a reflection submission never moves the
/// anchor, and a submitted override governs exactly one day — tomorrow's
/// `TodayState`, built fresh over the SAME `DailyTargetStore` the orchestrator
/// shares between Today and Reflection (`RootRouter.makeReflectionState()`),
/// must show the override rather than the curve; the day after must be back
/// on the curve.
///
/// This differs from `PuffleyTests/Reflection/Domain/ReflectionStateTests.swift`
/// (Agent B's) in exactly the way the task asked for: B proves rules 1/2 by
/// reading `targetStore`/`planStore` directly after `submit()`. Nothing in
/// B's suite ever constructs a SECOND `TodayState` — the actual consumer of
/// the shared store, and the object whose screen is the whole point of
/// closing the loop — over the same stores with the clock advanced. That is
/// what this file adds.
private let day0 = Date(timeIntervalSince1970: 1_704_110_400) // 2024-01-01 12:00:00 UTC — same convention as B/existing suites

private func makeCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private let calendar = makeCalendar()

@MainActor
private func makePlan(anchor: Double = 20, rate: Double = 0.10, anchorDate: Date = day0) -> TaperPlan {
    TaperPlan(anchorValue: anchor, anchorDate: calendar.startOfDay(for: anchorDate),
              weeklyReductionRate: rate, floorTarget: 1)
}

/// A completed onboarding store seeded with `plan` — mirrors
/// `ReflectionStateTests.makeCompletedPlanStore`, needed here for the same
/// reason: `loadPlan()` only returns non-nil once `markComplete()` has run.
@MainActor
private func makeCompletedPlanStore(plan: TaperPlan) -> InMemoryOnboardingStore {
    let store = InMemoryOnboardingStore()
    try! store.save(plan: plan, baseline: Int(plan.anchorValue), pace: .steady)
    try! store.markComplete()
    return store
}

@MainActor
final class ReflectionLoopIntegrationTests: XCTestCase {

    // MARK: The loop closes — override governs tomorrow, curve resumes the day after

    func testOverrideAppliesToTomorrowsTodayThenTheDayAfterReturnsToTheCurve() throws {
        let plan = makePlan()
        let puffStore = InMemoryPuffStore()
        let targetStore = InMemoryDailyTargetStore()
        let planStore = makeCompletedPlanStore(plan: plan)

        let tomorrow = calendar.date(byAdding: .day, value: 1, to: day0)!
        let dayAfterTomorrow = calendar.date(byAdding: .day, value: 2, to: day0)!

        // Today, as the app builds it: TodayState materialises today's
        // record, Reflection is built over the SAME stores
        // (`RootRouter.makeReflectionState()`'s pairing).
        _ = TodayState(store: puffStore, plan: plan, targetStore: targetStore, clock: { day0 }, calendar: calendar)
        let reflection = ReflectionState(plan: plan, puffStore: puffStore, targetStore: targetStore,
                                         planStore: planStore, clock: { day0 }, calendar: calendar)

        let curveTomorrow = TaperCurve.curveTarget(on: tomorrow, plan: plan, calendar: calendar)
        let override = curveTomorrow + 37 // deliberately far from the curve so a fallthrough-to-curve bug can't hide
        reflection.tomorrowTarget = override
        try reflection.submit()

        // Tomorrow: a brand-new TodayState — never the same instance,
        // exactly like a fresh launch or `RootRouter.refresh()` — built over
        // the SAME shared puffStore/targetStore, clock advanced one day, and
        // reading the plan back out of planStore (proving submit() really
        // left it untouched, not just trusting the in-memory `plan` local).
        let tomorrowsPlan = try planStore.loadPlan()!
        let tomorrowsToday = TodayState(store: puffStore, plan: tomorrowsPlan, targetStore: targetStore,
                                        clock: { tomorrow }, calendar: calendar)
        XCTAssertEqual(tomorrowsToday.snapshot.target, override,
                       "tomorrow's Today must show the reflected override, not the raw curve")
        XCTAssertNotEqual(tomorrowsToday.snapshot.target, curveTomorrow)

        // The day after: the override was one day only (rule 2) — back on
        // the curve, computed from the ORIGINAL anchor (submit() never moved
        // it, so the curve is unchanged too).
        let dayAfterPlan = try planStore.loadPlan()!
        let dayAfterToday = TodayState(store: puffStore, plan: dayAfterPlan, targetStore: targetStore,
                                       clock: { dayAfterTomorrow }, calendar: calendar)
        let curveDayAfter = TaperCurve.curveTarget(on: dayAfterTomorrow, plan: plan, calendar: calendar)
        XCTAssertEqual(dayAfterToday.snapshot.target, curveDayAfter,
                       "the day after the override, Today must be back on the original curve")
    }

    // MARK: Confirm is a no-op on the anchor — reprove of rule 1, through the paired Today+Reflection the app actually builds

    /// B's `ReflectionStateTests.testSubmitBelowEqualAndAboveCurveAllLeaveTheAnchorByteIdentical`
    /// already proves this exhaustively at the domain level, in isolation.
    /// This is a thin integration-level rerun: `ReflectionState` built
    /// alongside a real `TodayState` over the same stores (today's record
    /// already materialised, as it would be by the time a user taps "Reflect
    /// on today"), confirming the curve's own prefill leaves the anchor
    /// byte-identical.
    func testConfirmingTheSuggestedTargetIsANoOpOnTheAnchorWithTodayAlreadyMaterialised() throws {
        let plan = makePlan()
        let puffStore = InMemoryPuffStore()
        let targetStore = InMemoryDailyTargetStore()
        let planStore = makeCompletedPlanStore(plan: plan)

        _ = TodayState(store: puffStore, plan: plan, targetStore: targetStore, clock: { day0 }, calendar: calendar)
        let reflection = ReflectionState(plan: plan, puffStore: puffStore, targetStore: targetStore,
                                         planStore: planStore, clock: { day0 }, calendar: calendar)

        // Confirm: tomorrowTarget is left at its prefill (the curve) —
        // the "one tap confirms the suggested value" path.
        try reflection.submit()

        let after = try planStore.loadPlan()!
        XCTAssertEqual(after.anchorValue, plan.anchorValue)
        XCTAssertEqual(after.anchorDate, plan.anchorDate)
    }

    // MARK: Reflected target visible on Today — the same-day, immediately-testable slice

    /// The task asks for "TodayContainerView's refresh path if reachable."
    /// It is not, without touching `Puffley/PuffleyApp.swift` — forbidden —
    /// or a view-inspection library this project doesn't have. What IS
    /// reachable and load-bearing: `RootRouter.refresh()` (called from
    /// `TodayContainerView`'s `.sheet(onDismiss:)`) does nothing but
    /// reconstruct `TodayState` from the shared stores — no other state
    /// transfer happens. `testOverrideAppliesToTomorrowsTodayThenTheDayAfter...`
    /// above already proves that reconstruction sees the override once the
    /// day rolls over. This test proves the SAME-DAY half: the moment
    /// `submit()` returns, a snapshot rebuilt from the shared store already
    /// carries the override in `snapshot.nextTarget` — Today's own
    /// "tomorrow" preview field — with no day advancement needed. Honest
    /// caveat: `TodayView` does not currently render `nextTarget` anywhere
    /// (`grep -rn "nextTarget" Puffley/Features/Tracking` finds it only in
    /// `TodayState`/`TodaySnapshot`, never in a View file), so this proves
    /// the DATA layer closes the loop immediately; there is no on-screen
    /// surface for it to visibly change same-day yet.
    func testTodaySnapshotNextTargetReflectsAnOverrideImmediatelyAfterSubmit() throws {
        let plan = makePlan()
        let puffStore = InMemoryPuffStore()
        let targetStore = InMemoryDailyTargetStore()
        let planStore = makeCompletedPlanStore(plan: plan)

        let today = TodayState(store: puffStore, plan: plan, targetStore: targetStore, clock: { day0 }, calendar: calendar)
        let reflection = ReflectionState(plan: plan, puffStore: puffStore, targetStore: targetStore,
                                         planStore: planStore, clock: { day0 }, calendar: calendar)

        let tomorrow = calendar.date(byAdding: .day, value: 1, to: day0)!
        let curveTomorrow = TaperCurve.curveTarget(on: tomorrow, plan: plan, calendar: calendar)
        XCTAssertEqual(today.snapshot.nextTarget, curveTomorrow, "precondition: before reflecting, nextTarget is the bare curve")

        let override = curveTomorrow + 9
        reflection.tomorrowTarget = override
        try reflection.submit()

        // Exactly what `RootRouter.refresh()` does on sheet dismissal: call
        // `refresh()` on the SAME TodayState instance — not construct a new
        // one — so this is a faithful proxy for the container's real path.
        today.refresh()

        XCTAssertEqual(today.snapshot.nextTarget, override, "Today's own refresh path must pick up the reflected override immediately")
    }
}

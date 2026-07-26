import XCTest
@testable import Puffley

/// Behavioural re-anchor offer, at integration level — same scenario shape as
/// `PuffleyTests/Reflection/Domain/ReflectionStateTests.swift`'s offer tests,
/// but built the way the app actually builds it: a `TodayState` materialises
/// the PAST day being checked for the S8 property (rather than a manual
/// `targetStore.upsert(...)`, which is how B's `testAcceptingTheOfferDoesNot
/// ChangeResolveTargetForAnAlreadyMaterialisedPastDay` seeds it), and
/// `ReflectionState` is paired with `TodayState` over the same shared stores
/// (`RootRouter.makeReflectionState()`'s pairing).
private let day0 = Date(timeIntervalSince1970: 1_704_110_400) // 2024-01-01 12:00:00 UTC

private func makeCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private let calendar = makeCalendar()

@MainActor
private func makePlan(anchor: Double = 10, rate: Double = 0, anchorDate: Date) -> TaperPlan {
    TaperPlan(anchorValue: anchor, anchorDate: calendar.startOfDay(for: anchorDate),
              weeklyReductionRate: rate, floorTarget: 1)
}

@MainActor
private func makeCompletedPlanStore(plan: TaperPlan) -> InMemoryOnboardingStore {
    let store = InMemoryOnboardingStore()
    try! store.save(plan: plan, baseline: Int(plan.anchorValue), pace: .steady)
    try! store.markComplete()
    return store
}

/// Seeds the trailing-7-calendar-day window (offsets 0...6 back from `day0`)
/// with actuals that make the behavioural condition hold: 5 days at 20
/// (exceeding a flat target of 10), 2 days at 3 (not exceeding).
@MainActor
private func seedOffendingWeek(into puffStore: PuffStore) {
    let counts = [20, 20, 20, 20, 20, 3, 3]
    for (offset, count) in counts.enumerated() {
        let day = calendar.date(byAdding: .day, value: -offset, to: day0)!
        try! puffStore.append(PuffEntry(timestamp: day, count: count, isEstimate: false))
    }
}

@MainActor
final class ReflectionBehaviouralOfferIntegrationTests: XCTestCase {

    // MARK: Surfacing changes nothing; decline changes nothing

    func testSurfacingTheOfferAtIntegrationLevelChangesNoPlanState() throws {
        let anchorDate = calendar.date(byAdding: .day, value: -30, to: day0)!
        let plan = makePlan(anchorDate: anchorDate)
        let puffStore = InMemoryPuffStore()
        seedOffendingWeek(into: puffStore)
        let targetStore = InMemoryDailyTargetStore()
        let planStore = makeCompletedPlanStore(plan: plan)

        _ = TodayState(store: puffStore, plan: plan, targetStore: targetStore, clock: { day0 }, calendar: calendar)
        let reflection = ReflectionState(plan: plan, puffStore: puffStore, targetStore: targetStore,
                                         planStore: planStore, clock: { day0 }, calendar: calendar)

        XCTAssertNotNil(reflection.reanchorOffer, "precondition: the offer must actually surface")
        let untouched = try planStore.loadPlan()!
        XCTAssertEqual(untouched.anchorValue, plan.anchorValue)
        XCTAssertEqual(untouched.anchorDate, plan.anchorDate)
    }

    func testDecliningAtIntegrationLevelChangesNoPlanStateAndClearsTheOfferOnThatInstance() throws {
        let anchorDate = calendar.date(byAdding: .day, value: -30, to: day0)!
        let plan = makePlan(anchorDate: anchorDate)
        let puffStore = InMemoryPuffStore()
        seedOffendingWeek(into: puffStore)
        let targetStore = InMemoryDailyTargetStore()
        let planStore = makeCompletedPlanStore(plan: plan)

        _ = TodayState(store: puffStore, plan: plan, targetStore: targetStore, clock: { day0 }, calendar: calendar)
        let reflection = ReflectionState(plan: plan, puffStore: puffStore, targetStore: targetStore,
                                         planStore: planStore, clock: { day0 }, calendar: calendar)

        reflection.declineReanchor()

        XCTAssertNil(reflection.reanchorOffer)
        let after = try planStore.loadPlan()!
        XCTAssertEqual(after.anchorValue, plan.anchorValue)
        XCTAssertEqual(after.anchorDate, plan.anchorDate)
    }

    /// **Real finding, not a defect I can fix (production code is
    /// forbidden).** `ReflectionState.suppressedUntil` is `private var` —
    /// per-instance, in-memory state. `RootRouter.makeReflectionState()`
    /// constructs a NEW `ReflectionState` every time the user taps "Reflect
    /// on today" (`TodayContainerView`'s button action calls `makeReflection()`
    /// fresh, not a memoized reference — `Puffley/PuffleyApp.swift`). So the
    /// 7-day suppression contract rule 5 promises ("declining ... suppresses
    /// the offer for 7 days") holds only for the lifetime of the SHEET the
    /// user declined it in. Close the sheet and reopen Reflection — even
    /// seconds later, same session — and the offer resurfaces, because the
    /// fresh `ReflectionState` has no memory of the decline. `ReflectionState.swift`'s
    /// own header comment on `suppressedUntil` acknowledges this is a
    /// "contract ambiguity, not resolved unilaterally here" — this test
    /// makes the gap concrete and reproducible. B's domain suite could never
    /// see this: every one of its offer tests uses a single `ReflectionState`
    /// instance, so the per-instance scoping is invisible there. It only
    /// shows up when you build Reflection twice, the way the real app does.
    func testDeclineDoesNotSurviveAFreshReflectionStateAcrossASheetReopen() throws {
        let anchorDate = calendar.date(byAdding: .day, value: -30, to: day0)!
        let plan = makePlan(anchorDate: anchorDate)
        let puffStore = InMemoryPuffStore()
        seedOffendingWeek(into: puffStore)
        let targetStore = InMemoryDailyTargetStore()
        let planStore = makeCompletedPlanStore(plan: plan)

        _ = TodayState(store: puffStore, plan: plan, targetStore: targetStore, clock: { day0 }, calendar: calendar)

        let firstSheet = ReflectionState(plan: plan, puffStore: puffStore, targetStore: targetStore,
                                         planStore: planStore, clock: { day0 }, calendar: calendar)
        XCTAssertNotNil(firstSheet.reanchorOffer, "precondition")
        firstSheet.declineReanchor()
        XCTAssertNil(firstSheet.reanchorOffer, "declined on the instance the user actually interacted with")

        // The user dismisses the sheet and taps "Reflect on today" again —
        // `RootRouter.makeReflectionState()` builds a BRAND NEW
        // `ReflectionState`, same clock (still the same calendar day), same
        // shared stores.
        let secondSheet = ReflectionState(plan: plan, puffStore: puffStore, targetStore: targetStore,
                                          planStore: planStore, clock: { day0 }, calendar: calendar)

        XCTAssertNotNil(
            secondSheet.reanchorOffer,
            "DOCUMENTED GAP vs contract rule 5: a fresh ReflectionState has no persisted suppression, so the " +
            "declined offer resurfaces on the very next sheet presentation, same session, well within the " +
            "promised 7-day window"
        )
    }

    // MARK: Accept moves the anchor, records .behaviouralReanchor, and leaves a TodayState-materialised past day untouched (S8)

    func testAcceptMovesTheAnchorRecordsTheSourceAndLeavesATodayStateMaterialisedPastDayUntouched() throws {
        let anchorDate = calendar.date(byAdding: .day, value: -30, to: day0)!
        let plan = makePlan(anchorDate: anchorDate)
        let puffStore = InMemoryPuffStore()
        seedOffendingWeek(into: puffStore)
        let targetStore = InMemoryDailyTargetStore()
        let planStore = makeCompletedPlanStore(plan: plan)

        // Materialise a PAST day the way the real app does — by building a
        // TodayState for that day, not a hand-constructed
        // `DailyTargetRecord`. This is what makes the assertion below an
        // integration-level proof of the S8 property rather than a rerun of
        // B's domain-level one.
        let pastDay = calendar.date(byAdding: .day, value: -10, to: day0)!
        let pastToday = TodayState(store: puffStore, plan: plan, targetStore: targetStore,
                                   clock: { pastDay }, calendar: calendar)
        let pastMaterialisedTarget = pastToday.snapshot.target
        XCTAssertEqual(try targetStore.record(onDayOf: pastDay, calendar: calendar)?.source, .curveMaterialised,
                       "precondition: the past day really was materialised, not just computed")

        _ = TodayState(store: puffStore, plan: plan, targetStore: targetStore, clock: { day0 }, calendar: calendar)
        let reflection = ReflectionState(plan: plan, puffStore: puffStore, targetStore: targetStore,
                                         planStore: planStore, clock: { day0 }, calendar: calendar)
        XCTAssertNotNil(reflection.reanchorOffer, "precondition")

        try reflection.acceptReanchor()

        let updatedPlan = try planStore.loadPlan()!
        XCTAssertEqual(updatedPlan.anchorValue, 20, "median7([20,20,20,20,20,3,3]) == 20")
        let tomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: day0)!)
        XCTAssertEqual(updatedPlan.anchorDate, tomorrow)
        XCTAssertNotEqual(updatedPlan.anchorValue, plan.anchorValue, "accept really does move the anchor")

        let tomorrowRecord = try targetStore.record(onDayOf: tomorrow, calendar: calendar)
        XCTAssertEqual(tomorrowRecord?.source, .behaviouralReanchor)
        XCTAssertEqual(tomorrowRecord?.value, 20)

        // S8, at integration level: resolveTarget for the past day — the one
        // TodayState itself materialised, not a test-constructed record —
        // is unchanged now that the anchor has moved forward of it.
        let recordsAfter = try targetStore.records()
        XCTAssertEqual(
            TaperCurve.resolveTarget(on: pastDay, plan: updatedPlan, records: recordsAfter, calendar: calendar),
            pastMaterialisedTarget,
            "a past day TodayState itself materialised must be unchanged by the behavioural re-anchor"
        )
    }
}

import XCTest
@testable import Puffley

/// Deterministic clock/calendar, mirroring `TodayStateTests.swift`'s
/// convention. Domain-level coverage for the load-bearing rules 1-7 in
/// `docs/phase-4-api-contract.md`.
private let referenceDate = Date(timeIntervalSince1970: 1_704_110_400) // 2024-01-01 12:00:00 UTC

private func makeCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private let calendar = makeCalendar()

@MainActor
private func makePlan(anchor: Double = 10, rate: Double = 0, floor: Int = 1,
                      anchorDate: Date = referenceDate) -> TaperPlan {
    TaperPlan(anchorValue: anchor, anchorDate: calendar.startOfDay(for: anchorDate),
              weeklyReductionRate: rate, floorTarget: floor)
}

/// A completed onboarding store seeded with `plan`, so `planStore.loadPlan()`
/// reflects live mutations `updatePlan` makes — `InMemoryOnboardingStore`
/// only returns a plan once `markComplete()` has succeeded.
@MainActor
private func makeCompletedPlanStore(plan: TaperPlan) -> InMemoryOnboardingStore {
    let store = InMemoryOnboardingStore()
    try! store.save(plan: plan, baseline: Int(plan.anchorValue), pace: .steady)
    try! store.markComplete()
    return store
}

@MainActor
private func seedEntry(_ store: PuffStore, count: Int, on date: Date) {
    guard count > 0 else { return }
    try? store.append(PuffEntry(timestamp: date, count: count, isEstimate: false))
}

@MainActor
final class ReflectionStateTests: XCTestCase {

    // MARK: Rule 1 — a submission never writes anchorValue/anchorDate, in any direction

    func testSubmitBelowEqualAndAboveCurveAllLeaveTheAnchorByteIdentical() throws {
        for (label, delta) in [("below", -5), ("equal", 0), ("above", 5)] {
            let plan = makePlan(anchor: 10, rate: 0)
            let planStore = makeCompletedPlanStore(plan: plan)
            let targetStore = InMemoryDailyTargetStore()
            let state = ReflectionState(plan: plan, puffStore: InMemoryPuffStore(), targetStore: targetStore,
                                        planStore: planStore, clock: { referenceDate }, calendar: calendar)
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: referenceDate)!
            let curve = TaperCurve.curveTarget(on: tomorrow, plan: plan, calendar: calendar)

            state.tomorrowTarget = curve + delta
            try state.submit()

            let after = try planStore.loadPlan()!
            XCTAssertEqual(after.anchorValue, plan.anchorValue, label)
            XCTAssertEqual(after.anchorDate, plan.anchorDate, label)

            let record = try targetStore.record(onDayOf: tomorrow, calendar: calendar)
            XCTAssertEqual(record?.value, curve + delta, label)
            let expectedSource: DailyTargetSource = delta == 0 ? .reflectionConfirm : .reflectionOverride
            XCTAssertEqual(record?.source, expectedSource, label)
        }
    }

    // MARK: Rule 2 — an override applies to exactly one day

    func testAfterSubmittingAnOverrideTheDayAfterFallsBackToTheCurve() throws {
        let plan = makePlan(anchor: 10, rate: 0.10)
        let planStore = makeCompletedPlanStore(plan: plan)
        let targetStore = InMemoryDailyTargetStore()
        let state = ReflectionState(plan: plan, puffStore: InMemoryPuffStore(), targetStore: targetStore,
                                    planStore: planStore, clock: { referenceDate }, calendar: calendar)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: referenceDate)!
        let dayAfter = calendar.date(byAdding: .day, value: 2, to: referenceDate)!

        state.tomorrowTarget = 999 // a large override
        try state.submit()

        let records = try targetStore.records()
        XCTAssertEqual(
            TaperCurve.resolveTarget(on: dayAfter, plan: plan, records: records, calendar: calendar),
            TaperCurve.curveTarget(on: dayAfter, plan: plan, calendar: calendar)
        )
    }

    // MARK: Rule 6 — prefill is curveTarget(d+1), never actualCount; floor enforced

    func testInitialTomorrowTargetIsTheReflectionPrefillNotTodaysActual() {
        let plan = makePlan(anchor: 10, rate: 0.10)
        let puff = InMemoryPuffStore()
        seedEntry(puff, count: 999, on: referenceDate) // a large actual that must NOT leak into the prefill
        let state = ReflectionState(plan: plan, puffStore: puff, targetStore: InMemoryDailyTargetStore(),
                                    planStore: InMemoryOnboardingStore(), clock: { referenceDate }, calendar: calendar)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: referenceDate)!

        XCTAssertEqual(state.tomorrowTarget, TaperCurve.reflectionPrefill(for: tomorrow, plan: plan, calendar: calendar))
        XCTAssertNotEqual(state.tomorrowTarget, 999)
    }

    func testSubmitClampsBelowFloorTargetUpToTheFloor() throws {
        let plan = makePlan(anchor: 10, rate: 0, floor: 4)
        let targetStore = InMemoryDailyTargetStore()
        let state = ReflectionState(plan: plan, puffStore: InMemoryPuffStore(), targetStore: targetStore,
                                    planStore: InMemoryOnboardingStore(), clock: { referenceDate }, calendar: calendar)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: referenceDate)!

        state.tomorrowTarget = 0
        try state.submit()

        let record = try targetStore.record(onDayOf: tomorrow, calendar: calendar)
        XCTAssertEqual(record?.value, 4, "clamped to floorTarget, never 0")
        XCTAssertGreaterThanOrEqual(record!.value, plan.floorTarget)
    }

    // MARK: Rule 7 — once per day, skippable

    func testAlreadyReflectedTodayIsTrueOnlyAfterSubmittingTomorrowsRecord() throws {
        let plan = makePlan()
        let targetStore = InMemoryDailyTargetStore()
        let state = ReflectionState(plan: plan, puffStore: InMemoryPuffStore(), targetStore: targetStore,
                                    planStore: InMemoryOnboardingStore(), clock: { referenceDate }, calendar: calendar)
        XCTAssertFalse(state.alreadyReflectedToday)

        try state.submit()

        XCTAssertTrue(state.alreadyReflectedToday)
    }

    // MARK: Behavioural offer — shouldOfferReanchor / acceptReanchor / declineReanchor

    /// A plan with a flat target of 10/day, and 7 days of history where the
    /// user logged 20 on 5 days and 3 on 2 days — 5/7 exceeding, so the
    /// offer should fire with suggestedAnchor == median7([20,20,20,20,20,3,3]) == 20.
    private func makeOfferScenario() -> (plan: TaperPlan, puff: InMemoryPuffStore, targetStore: InMemoryDailyTargetStore, planStore: InMemoryOnboardingStore) {
        let anchorDate = calendar.date(byAdding: .day, value: -30, to: referenceDate)!
        let plan = makePlan(anchor: 10, rate: 0, floor: 1, anchorDate: anchorDate)
        let puff = InMemoryPuffStore()
        let counts = [20, 20, 20, 20, 20, 3, 3] // offsets 0...6 from referenceDate, going backward
        for (offset, count) in counts.enumerated() {
            let day = calendar.date(byAdding: .day, value: -offset, to: referenceDate)!
            seedEntry(puff, count: count, on: day)
        }
        return (plan, puff, InMemoryDailyTargetStore(), makeCompletedPlanStore(plan: plan))
    }

    func testReanchorOfferFiresWhenActualExceedsTargetOnAtLeastFiveOfSevenDays() {
        let scenario = makeOfferScenario()
        let state = ReflectionState(plan: scenario.plan, puffStore: scenario.puff, targetStore: scenario.targetStore,
                                    planStore: scenario.planStore, clock: { referenceDate }, calendar: calendar)

        XCTAssertEqual(state.reanchorOffer, ReanchorOffer(suggestedAnchor: 20))
    }

    func testSurfacingTheOfferAloneChangesNoPlanState() throws {
        let scenario = makeOfferScenario()
        let state = ReflectionState(plan: scenario.plan, puffStore: scenario.puff, targetStore: scenario.targetStore,
                                    planStore: scenario.planStore, clock: { referenceDate }, calendar: calendar)
        XCTAssertNotNil(state.reanchorOffer, "precondition: the offer must actually be surfaced")

        // Ignored — no accept, no decline.
        let untouched = try scenario.planStore.loadPlan()!
        XCTAssertEqual(untouched.anchorValue, scenario.plan.anchorValue)
        XCTAssertEqual(untouched.anchorDate, scenario.plan.anchorDate)
    }

    func testAcceptReanchorSetsMedian7AnchorTomorrowAndPersistsBehaviouralRecord() throws {
        let scenario = makeOfferScenario()
        let state = ReflectionState(plan: scenario.plan, puffStore: scenario.puff, targetStore: scenario.targetStore,
                                    planStore: scenario.planStore, clock: { referenceDate }, calendar: calendar)
        let tomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: referenceDate)!)

        try state.acceptReanchor()

        let updated = try scenario.planStore.loadPlan()!
        XCTAssertEqual(updated.anchorValue, 20)
        XCTAssertEqual(updated.anchorDate, tomorrow)
        XCTAssertEqual(updated.weeklyReductionRate, scenario.plan.weeklyReductionRate, "pace is untouched by re-anchoring")
        XCTAssertEqual(updated.floorTarget, scenario.plan.floorTarget)

        let record = try scenario.targetStore.record(onDayOf: tomorrow, calendar: calendar)
        XCTAssertEqual(record?.value, 20)
        XCTAssertEqual(record?.source, .behaviouralReanchor)
    }

    func testDeclineReanchorChangesNoPlanStateAndClearsTheOffer() throws {
        let scenario = makeOfferScenario()
        let state = ReflectionState(plan: scenario.plan, puffStore: scenario.puff, targetStore: scenario.targetStore,
                                    planStore: scenario.planStore, clock: { referenceDate }, calendar: calendar)

        state.declineReanchor()

        XCTAssertNil(state.reanchorOffer)
        let after = try scenario.planStore.loadPlan()!
        XCTAssertEqual(after.anchorValue, scenario.plan.anchorValue)
        XCTAssertEqual(after.anchorDate, scenario.plan.anchorDate)
    }

    func testReanchorOfferDoesNotFireWithOnlyFourOfSevenDaysExceeding() {
        let anchorDate = calendar.date(byAdding: .day, value: -30, to: referenceDate)!
        let plan = makePlan(anchor: 10, rate: 0, floor: 1, anchorDate: anchorDate)
        let puff = InMemoryPuffStore()
        let counts = [20, 20, 20, 20, 3, 3, 3] // only 4 exceeding
        for (offset, count) in counts.enumerated() {
            seedEntry(puff, count: count, on: calendar.date(byAdding: .day, value: -offset, to: referenceDate)!)
        }
        let state = ReflectionState(plan: plan, puffStore: puff, targetStore: InMemoryDailyTargetStore(),
                                    planStore: InMemoryOnboardingStore(), clock: { referenceDate }, calendar: calendar)

        XCTAssertNil(state.reanchorOffer)
    }

    // MARK: Rule 3/4 — the S8 regression: re-anchoring must not change an
    // already-materialised past day's resolveTarget.

    func testAcceptingTheOfferDoesNotChangeResolveTargetForAnAlreadyMaterialisedPastDay() throws {
        let scenario = makeOfferScenario()
        let pastDay = calendar.date(byAdding: .day, value: -10, to: referenceDate)!
        let materialisedValue = TaperCurve.curveTarget(on: pastDay, plan: scenario.plan, calendar: calendar)
        try scenario.targetStore.upsert(
            DailyTargetRecord(date: calendar.startOfDay(for: pastDay), value: materialisedValue, source: .curveMaterialised),
            calendar: calendar
        )

        let state = ReflectionState(plan: scenario.plan, puffStore: scenario.puff, targetStore: scenario.targetStore,
                                    planStore: scenario.planStore, clock: { referenceDate }, calendar: calendar)
        try state.acceptReanchor()

        let updatedPlan = try scenario.planStore.loadPlan()!
        let recordsAfter = try scenario.targetStore.records()
        XCTAssertEqual(
            TaperCurve.resolveTarget(on: pastDay, plan: updatedPlan, records: recordsAfter, calendar: calendar),
            materialisedValue,
            "the S8 regression: a moved anchor must never rewrite an already-materialised past day"
        )
    }
}

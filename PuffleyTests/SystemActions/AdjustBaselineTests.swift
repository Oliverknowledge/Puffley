import XCTest
@testable import Puffley

/// Adjust-baseline domain (contract §6). Changing the baseline is a future-only
/// anchor rewrite: it re-anchors to the start of tomorrow with the new baseline,
/// preserves rate and floor, and changes NO already-rendered target for any day
/// ≤ today. The history-preservation test is end-to-end: seed persisted targets,
/// adjust, verify past targets are identical and future days recompute from the
/// new anchor.
final class AdjustBaselineTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private var now: Date { Date(timeIntervalSince1970: 1_700_049_600) } // 2023-11-15 12:00 UTC
    private var today: Date { calendar.startOfDay(for: now) }
    private var tomorrow: Date { calendar.date(byAdding: .day, value: 1, to: today)! }

    private func currentPlan(anchorDaysAgo: Int = 14, baseline: Double = 80,
                             rate: Double = TaperPace.steady.weeklyReductionRate,
                             floor: Int = 5) -> TaperPlan {
        let anchor = calendar.date(byAdding: .day, value: -anchorDaysAgo, to: today)!
        return TaperPlan(anchorValue: baseline, anchorDate: anchor, weeklyReductionRate: rate, floorTarget: floor)
    }

    // MARK: revisedPlan

    func testRevisedPlanReAnchorsToTomorrowWithTheNewBaseline() throws {
        let current = currentPlan()

        let revised = AdjustBaseline.revisedPlan(current: current, newBaseline: 50, now: now, calendar: calendar)

        XCTAssertEqual(revised.anchorValue, 50)
        XCTAssertEqual(revised.anchorDate, tomorrow, "anchor moves to the start of tomorrow")
    }

    func testRevisedPlanPreservesRateAndFloor() throws {
        let current = currentPlan(rate: TaperPace.faster.weeklyReductionRate, floor: 3)

        let revised = AdjustBaseline.revisedPlan(current: current, newBaseline: 42, now: now, calendar: calendar)

        XCTAssertEqual(revised.weeklyReductionRate, current.weeklyReductionRate, "pace is a separate decision — unchanged")
        XCTAssertEqual(revised.floorTarget, current.floorTarget)
    }

    // MARK: preview

    func testPreviewTodayIsTheCurrentPlanTargetAndUnaffectedByNewBaseline() throws {
        let current = currentPlan()

        let low = AdjustBaseline.preview(current: current, newBaseline: 10, now: now, calendar: calendar)
        let high = AdjustBaseline.preview(current: current, newBaseline: 200, now: now, calendar: calendar)

        let expectedToday = TaperCurve.curveTarget(on: now, plan: current, calendar: calendar)
        XCTAssertEqual(low.todayTarget, expectedToday)
        XCTAssertEqual(low.todayTarget, high.todayTarget, "today's target does not move when the new baseline changes")
    }

    func testPreviewTomorrowIsTheFirstTargetOfTheNewCurve() throws {
        let current = currentPlan()

        let preview = AdjustBaseline.preview(current: current, newBaseline: 50, now: now, calendar: calendar)

        // Tomorrow is day 0 of the new anchor -> the new baseline itself (above floor).
        XCTAssertEqual(preview.tomorrowNewTarget, 50, "the first new target is the new baseline")
    }

    func testPreviewTomorrowRespectsTheFloor() throws {
        let current = currentPlan(floor: 20)

        let preview = AdjustBaseline.preview(current: current, newBaseline: 5, now: now, calendar: calendar)

        XCTAssertEqual(preview.tomorrowNewTarget, 20, "a new baseline below the floor is clamped up to the floor")
    }

    // MARK: history preserved — end-to-end

    func testAdjustingBaselinePreservesEveryPastTargetAndRecomputesTheFuture() throws {
        // Seed persisted targets for today and the two prior days — the
        // "already-rendered" history a real user would have accumulated.
        let store = InMemoryDailyTargetStore()
        let day2Ago = calendar.date(byAdding: .day, value: -2, to: today)!
        let day1Ago = calendar.date(byAdding: .day, value: -1, to: today)!
        let seeded: [DailyTargetRecord] = [
            DailyTargetRecord(date: day2Ago, value: 74, source: .curveMaterialised),
            DailyTargetRecord(date: day1Ago, value: 72, source: .reflectionOverride),
            DailyTargetRecord(date: today, value: 70, source: .curveMaterialised),
        ]
        for record in seeded { try store.upsert(record, calendar: calendar) }

        // Persist the current plan, then adjust the baseline and persist the revision.
        let onboarding = InMemoryOnboardingStore()
        let current = currentPlan()
        try onboarding.save(plan: current, baseline: 80, pace: .steady)
        try onboarding.markComplete()

        let recordsBefore = try store.records()
        let revised = AdjustBaseline.revisedPlan(current: current, newBaseline: 50, now: now, calendar: calendar)
        try onboarding.updatePlan(revised)

        // 1) The adjustment touches NO persisted record.
        let recordsAfter = try store.records()
        XCTAssertEqual(Set(recordsAfter.map(\.id)), Set(recordsBefore.map(\.id)),
                       "adjusting the baseline writes no target records")
        for record in seeded {
            let stored = try XCTUnwrap(try store.record(onDayOf: record.date, calendar: calendar))
            XCTAssertEqual(stored.value, record.value, "past target for \(record.date) is unchanged")
        }

        // 2) resolveTarget for past days still returns the persisted history under the NEW plan.
        let loaded = try onboarding.loadPlan()
        XCTAssertEqual(loaded, revised, "the persisted plan is the revised one")
        for record in seeded {
            let resolved = TaperCurve.resolveTarget(on: record.date, plan: revised,
                                                    records: recordsAfter, calendar: calendar)
            XCTAssertEqual(resolved, record.value,
                           "a day ≤ today with a record resolves to that record, not the new curve")
        }

        // 3) Future days (no record) recompute from the new anchor.
        let futureResolved = TaperCurve.resolveTarget(on: tomorrow, plan: revised,
                                                      records: recordsAfter, calendar: calendar)
        let futureCurve = TaperCurve.curveTarget(on: tomorrow, plan: revised, calendar: calendar)
        XCTAssertEqual(futureResolved, futureCurve, "an unrecorded future day follows the new curve")
        XCTAssertEqual(futureResolved, 50, "tomorrow is the new baseline")

        // And the new future curve genuinely differs from the old one.
        let oldFuture = TaperCurve.curveTarget(on: tomorrow, plan: current, calendar: calendar)
        XCTAssertNotEqual(futureResolved, oldFuture, "the future actually re-anchored (sanity check)")
    }
}

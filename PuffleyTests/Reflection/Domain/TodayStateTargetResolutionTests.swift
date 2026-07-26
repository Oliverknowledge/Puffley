import XCTest
@testable import Puffley

/// B5: `TodayState`'s Phase 4 rewiring — target resolution via
/// `DailyTargetStore` + `TaperCurve.resolveTarget`, and materialisation of
/// today's record on first compute. Complements
/// `PuffleyTests/Tracking/Domain/TodayStateTests.swift` (Agent C's, Phase 3
/// behaviour) without duplicating it — this file covers only what Phase 4
/// added.
private let referenceDate = Date(timeIntervalSince1970: 1_704_110_400) // 2024-01-01 12:00:00 UTC

private func makeCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private let calendar = makeCalendar()

@MainActor
private func makePlan(anchor: Double = 20, rate: Double = 0.10) -> TaperPlan {
    TaperPlan(anchorValue: anchor, anchorDate: calendar.startOfDay(for: referenceDate),
              weeklyReductionRate: rate, floorTarget: 1)
}

@MainActor
final class TodayStateTargetResolutionTests: XCTestCase {

    func testFirstComputeMaterialisesTodaysRecordFromTheCurve() throws {
        let plan = makePlan()
        let targetStore = InMemoryDailyTargetStore()
        let state = TodayState(store: InMemoryPuffStore(), plan: plan, targetStore: targetStore,
                               clock: { referenceDate }, calendar: calendar)

        let expected = TaperCurve.curveTarget(on: referenceDate, plan: plan, calendar: calendar)
        XCTAssertEqual(state.snapshot.target, expected)

        let record = try targetStore.record(onDayOf: referenceDate, calendar: calendar)
        XCTAssertEqual(record?.value, expected)
        XCTAssertEqual(record?.source, .curveMaterialised)
    }

    func testRepeatedRefreshDoesNotWriteASecondRecordForTheSameDay() throws {
        let plan = makePlan()
        let targetStore = InMemoryDailyTargetStore()
        let state = TodayState(store: InMemoryPuffStore(), plan: plan, targetStore: targetStore,
                               clock: { referenceDate }, calendar: calendar)

        state.logSingle()
        state.refresh()
        state.logSingle()

        let sameDayRecords = try targetStore.records().filter {
            calendar.isDate($0.date, inSameDayAs: referenceDate)
        }
        XCTAssertEqual(sameDayRecords.count, 1)
    }

    func testTodaysTargetHonoursAnAlreadyPersistedReflectionRecordRatherThanTheCurve() throws {
        let plan = makePlan()
        let targetStore = InMemoryDailyTargetStore()
        // Simulates yesterday's reflection having overridden today's target.
        let overrideValue = TaperCurve.curveTarget(on: referenceDate, plan: plan, calendar: calendar) + 50
        try targetStore.upsert(
            DailyTargetRecord(date: calendar.startOfDay(for: referenceDate), value: overrideValue, source: .reflectionOverride),
            calendar: calendar
        )

        let state = TodayState(store: InMemoryPuffStore(), plan: plan, targetStore: targetStore,
                               clock: { referenceDate }, calendar: calendar)

        XCTAssertEqual(state.snapshot.target, overrideValue)
        // Materialisation must never clobber it.
        XCTAssertEqual(try targetStore.record(onDayOf: referenceDate, calendar: calendar)?.source, .reflectionOverride)
    }

    func testNextTargetHonoursAPersistedRecordForTomorrowRatherThanTheCurve() throws {
        let plan = makePlan()
        let targetStore = InMemoryDailyTargetStore()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: referenceDate)!
        let curveTomorrow = TaperCurve.curveTarget(on: tomorrow, plan: plan, calendar: calendar)
        let reflectedTomorrow = curveTomorrow + 7
        try targetStore.upsert(
            DailyTargetRecord(date: calendar.startOfDay(for: tomorrow), value: reflectedTomorrow, source: .reflectionOverride),
            calendar: calendar
        )

        let state = TodayState(store: InMemoryPuffStore(), plan: plan, targetStore: targetStore,
                               clock: { referenceDate }, calendar: calendar)

        XCTAssertEqual(state.snapshot.nextTarget, reflectedTomorrow)
        XCTAssertNotEqual(state.snapshot.nextTarget, curveTomorrow)
    }

    func testNextTargetIsNeverMaterialisedOnlyTodayIs() throws {
        let plan = makePlan()
        let targetStore = InMemoryDailyTargetStore()
        let state = TodayState(store: InMemoryPuffStore(), plan: plan, targetStore: targetStore,
                               clock: { referenceDate }, calendar: calendar)
        _ = state.snapshot

        let tomorrow = calendar.date(byAdding: .day, value: 1, to: referenceDate)!
        XCTAssertNil(try targetStore.record(onDayOf: tomorrow, calendar: calendar),
                    "only today (past-or-present) is materialised; tomorrow is a forward-looking read")
    }

    func testPreviewFactoryInjectsAWorkingInMemoryDailyTargetStore() {
        let state = TodayState.preview(status: .normal)
        XCTAssertGreaterThan(state.snapshot.target, 0)
    }
}

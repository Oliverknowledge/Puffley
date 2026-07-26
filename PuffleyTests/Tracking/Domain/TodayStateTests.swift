import XCTest
@testable import Puffley

/// A fixed instant and a fixed-timezone calendar, so these tests are
/// deterministic regardless of the machine's local timezone.
private let referenceDate = Date(timeIntervalSince1970: 1_704_110_400) // 2024-01-01 12:00:00 UTC

private func makeCalendar(timeZoneIdentifier: String = "UTC") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: timeZoneIdentifier)!
    return calendar
}

private let calendar = makeCalendar()

private func makePlan(target: Int, rate: Double = 0, calendar: Calendar = calendar) -> TaperPlan {
    TaperPlan(anchorValue: Double(target), anchorDate: calendar.startOfDay(for: referenceDate),
              weeklyReductionRate: rate, floorTarget: 1)
}

/// Pre-seeds `count` puffs (a single exact entry) at `referenceDate`, then
/// builds a `TodayState` over it — for the status-threshold matrix, where
/// only the resulting `count` vs. `target` matters.
@MainActor
private func makeState(count: Int, target: Int, rate: Double = 0) -> TodayState {
    let store = InMemoryPuffStore()
    if count > 0 {
        try? store.append(PuffEntry(timestamp: referenceDate, count: count, isEstimate: false))
    }
    let plan = makePlan(target: target, rate: rate)
    return TodayState(store: store, plan: plan, targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)
}

@MainActor
final class TodayStateTests: XCTestCase {

    // MARK: Logging — always appends, never debounces (settled rule 3)

    func testLogSingleAppendsOneEntryCountOneNotEstimate() {
        let store = InMemoryPuffStore()
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        state.logSingle()

        let entries = try! store.allEntries()
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].count, 1)
        XCTAssertFalse(entries[0].isEstimate)
        XCTAssertEqual(state.snapshot.count, 1)
    }

    func testLogBatchAppendsOneEntryCountFiveIsEstimate() {
        let store = InMemoryPuffStore()
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        state.logBatch()

        let entries = try! store.allEntries()
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].count, 5)
        XCTAssertTrue(entries[0].isEstimate)
        XCTAssertEqual(state.snapshot.count, 5)
    }

    func testTwoRapidLogSingleCallsRegisterTwoPuffsNotOne() {
        let store = InMemoryPuffStore()
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        state.logSingle()
        state.logSingle()

        XCTAssertEqual(try! store.allEntries().count, 2, "no debounce/coalescing: each call is its own entry")
        XCTAssertEqual(state.snapshot.count, 2)
    }

    // MARK: Undo

    func testUndoRemovesTheMostRecentEntry() {
        let store = InMemoryPuffStore()
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        state.logSingle()
        XCTAssertTrue(state.snapshot.canUndo)

        state.undo()

        XCTAssertEqual(state.snapshot.count, 0)
        XCTAssertEqual(try! store.allEntries().count, 0)
        XCTAssertFalse(state.snapshot.canUndo)
    }

    func testUndoIsANoOpWhenCanUndoIsFalse() {
        // Simulates relaunch: a fresh TodayState over a pre-seeded store,
        // nothing logged this session yet.
        let store = InMemoryPuffStore()
        try! store.append(PuffEntry(timestamp: referenceDate, count: 5, isEstimate: false))
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)
        XCTAssertFalse(state.snapshot.canUndo, "canUndo is false until something is logged this session")

        state.undo()

        XCTAssertEqual(state.snapshot.count, 5, "undo must not touch history logged in a prior session")
    }

    func testUndoNeverTouchesAnEarlierEntry() {
        let store = InMemoryPuffStore()
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        state.logSingle() // entry A
        state.logSingle() // entry B — undo pointer now targets B only
        XCTAssertEqual(state.snapshot.count, 2)

        state.undo()

        XCTAssertEqual(state.snapshot.count, 1, "only B should be gone")
        XCTAssertFalse(state.snapshot.canUndo)

        state.undo() // no-op: pointer already cleared
        XCTAssertEqual(state.snapshot.count, 1, "a second undo must not reach back for A")
    }

    func testClearUndoKeepsTheEntryButDropsThePointer() {
        let store = InMemoryPuffStore()
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        state.logSingle()
        state.clearUndo()

        XCTAssertEqual(state.snapshot.count, 1, "clearUndo must not remove the entry")
        XCTAssertFalse(state.snapshot.canUndo)

        state.undo() // no-op now
        XCTAssertEqual(state.snapshot.count, 1)
    }

    // MARK: addRetroactive

    func testAddRetroactiveClampsAFutureTimestampToNow() {
        let store = InMemoryPuffStore()
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        state.addRetroactive(count: 3, at: referenceDate.addingTimeInterval(3600))

        XCTAssertEqual(try! store.allEntries().first?.timestamp, referenceDate)
    }

    func testAddRetroactiveClampsATimestampBeforeStartOfTodayToStartOfToday() {
        let store = InMemoryPuffStore()
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)
        let fiveDaysAgo = calendar.date(byAdding: .day, value: -5, to: referenceDate)!

        state.addRetroactive(count: 2, at: fiveDaysAgo)

        XCTAssertEqual(try! store.allEntries().first?.timestamp, calendar.startOfDay(for: referenceDate))
    }

    func testAddRetroactiveCoercesACountBelowOneToOne() {
        let store = InMemoryPuffStore()
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        state.addRetroactive(count: 0, at: referenceDate)
        XCTAssertEqual(try! store.allEntries().first?.count, 1)

        state.addRetroactive(count: -4, at: referenceDate)
        XCTAssertEqual(try! store.allEntries().last?.count, 1)
    }

    func testAddRetroactiveIsAlwaysAnEstimateAndIsNotUndoable() {
        let store = InMemoryPuffStore()
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        state.addRetroactive(count: 5, at: referenceDate)

        XCTAssertTrue(try! store.allEntries().first?.isEstimate ?? false)
        XCTAssertFalse(state.snapshot.canUndo, "only logSingle/logBatch set the undo pointer")
    }

    // MARK: Status thresholds — integer arithmetic, fires at 80% not 79%

    func testStatusThresholdsAtTarget100() {
        XCTAssertEqual(makeState(count: 0, target: 100).snapshot.status, .empty)
        XCTAssertEqual(makeState(count: 79, target: 100).snapshot.status, .normal)
        XCTAssertEqual(makeState(count: 80, target: 100).snapshot.status, .nearLimit)
        XCTAssertEqual(makeState(count: 99, target: 100).snapshot.status, .nearLimit)
        XCTAssertEqual(makeState(count: 100, target: 100).snapshot.status, .atLimit)
        XCTAssertEqual(makeState(count: 101, target: 100).snapshot.status, .overLimit)
    }

    func testStatusThresholdsWithASmallTarget() {
        // target == 1 leaves no room for normal/nearLimit below it.
        XCTAssertEqual(makeState(count: 0, target: 1).snapshot.status, .empty)
        XCTAssertEqual(makeState(count: 1, target: 1).snapshot.status, .atLimit)
        XCTAssertEqual(makeState(count: 2, target: 1).snapshot.status, .overLimit)
    }

    // MARK: remaining / nextTarget / containsEstimates

    func testRemainingIsSignedAndNegativeWhenOverTarget() {
        XCTAssertEqual(makeState(count: 12, target: 20).snapshot.remaining, 8)
        XCTAssertEqual(makeState(count: 20, target: 20).snapshot.remaining, 0)
        XCTAssertEqual(makeState(count: 25, target: 20).snapshot.remaining, -5)
    }

    func testNextTargetMatchesCurveTargetForTomorrow() {
        let plan = makePlan(target: 100, rate: 0.10) // nonzero rate: today and tomorrow must differ
        let store = InMemoryPuffStore()
        let state = TodayState(store: store, plan: plan, targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: referenceDate)!

        XCTAssertEqual(state.snapshot.nextTarget, TaperCurve.curveTarget(on: tomorrow, plan: plan, calendar: calendar))
        XCTAssertNotEqual(state.snapshot.nextTarget, state.snapshot.target)
    }

    func testContainsEstimatesTrueIffAnEstimateExists() {
        let store = InMemoryPuffStore()
        try! store.append(PuffEntry(timestamp: referenceDate, count: 5, isEstimate: false))
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)
        XCTAssertFalse(state.snapshot.containsEstimates)

        state.logBatch() // isEstimate == true

        XCTAssertTrue(state.snapshot.containsEstimates)
    }

    // MARK: Local-calendar grouping and midnight rollover

    func testYesterdaysEntryIsExcludedFromTodaysCount() {
        let store = InMemoryPuffStore()
        let yesterday = calendar.date(byAdding: .day, value: -1, to: referenceDate)!
        try! store.append(PuffEntry(timestamp: yesterday, count: 10, isEstimate: false))

        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        XCTAssertEqual(state.snapshot.count, 0)
        XCTAssertEqual(state.snapshot.status, .empty)
    }

    func testRefreshAfterCrossingMidnightMovesTheEntryOutOfToday() {
        final class ClockBox { var date: Date; init(_ date: Date) { self.date = date } }
        let clockBox = ClockBox(referenceDate)

        let store = InMemoryPuffStore()
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { clockBox.date }, calendar: calendar)
        state.logSingle()
        XCTAssertEqual(state.snapshot.count, 1)

        clockBox.date = calendar.date(byAdding: .day, value: 1, to: referenceDate)!
        state.refresh()

        XCTAssertEqual(state.snapshot.count, 0, "the same entry is now yesterday's")
        XCTAssertEqual(state.snapshot.status, .empty)
    }

    // MARK: Timezone injection

    func testSameInstantsGroupDifferentlyAcrossTimezoneCalendars() {
        let utc = makeCalendar(timeZoneIdentifier: "UTC")
        let newYork = makeCalendar(timeZoneIdentifier: "America/New_York")

        var components = DateComponents(year: 2024, month: 1, day: 1, hour: 0, minute: 30)
        let entryTimestamp = utc.date(from: components)! // 2024-01-01 00:30 UTC == 2023-12-31 19:30 NY

        components.hour = 23
        let now = utc.date(from: components)! // 2024-01-01 23:00 UTC == 2024-01-01 18:00 NY; same UTC day as the entry

        let store = InMemoryPuffStore()
        try! store.append(PuffEntry(timestamp: entryTimestamp, count: 4, isEstimate: false))
        let plan = TaperPlan(anchorValue: 20, anchorDate: utc.startOfDay(for: now), weeklyReductionRate: 0, floorTarget: 1)

        let utcState = TodayState(store: store, plan: plan, targetStore: InMemoryDailyTargetStore(), clock: { now }, calendar: utc)
        XCTAssertEqual(utcState.snapshot.count, 4, "UTC sees the entry on the same calendar day as now")

        let newYorkState = TodayState(store: store, plan: plan, targetStore: InMemoryDailyTargetStore(), clock: { now }, calendar: newYork)
        XCTAssertEqual(newYorkState.snapshot.count, 0, "in New York the entry falls on the previous local day")
    }

    // MARK: preview(...)

    func testPreviewProducesTheRequestedStatus() {
        for status: TodayStatus in [.empty, .normal, .nearLimit, .atLimit, .overLimit] {
            XCTAssertEqual(TodayState.preview(status: status).snapshot.status, status, "\(status)")
        }
    }

    func testPreviewCanUndoDefaultsFalse() {
        XCTAssertFalse(TodayState.preview(status: .normal).snapshot.canUndo)
    }

    func testPreviewCanUndoTrueMakesUndoRemoveTheSeededEntry() {
        let state = TodayState.preview(status: .normal, count: 5, target: 20, canUndo: true)
        XCTAssertTrue(state.snapshot.canUndo)
        state.undo()
        XCTAssertEqual(state.snapshot.count, 0)
    }
}

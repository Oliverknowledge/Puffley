import XCTest
import SwiftData
@testable import Puffley

/// Integration coverage for `TodayState` driven against the REAL
/// `SwiftDataPuffStore` — the exact stack `PuffleyApp`/`RootRouter` wires up
/// (`Puffley/PuffleyApp.swift`: `TodayState(store: puffStore, plan: plan)`
/// where `puffStore` is a `SwiftDataPuffStore`).
///
/// `PuffleyTests/Tracking/Domain/TodayStateTests.swift` (Agent B) exercises
/// `TodayState`'s logic exhaustively but exclusively against
/// `InMemoryPuffStore`. Nothing in that file crosses the SwiftData
/// mapping/persistence boundary while going through `TodayState`'s public
/// API — `PuffStoreTests` round-trips `SwiftDataPuffStore` directly, but
/// never through `TodayState`. This file closes that gap: same behaviours
/// B already proved against `InMemoryPuffStore`, re-run against the real
/// integrated store, so a defect that only shows up in the
/// `PuffEntry` <-> `PuffEntryModel` mapping (or in `ModelContext`
/// save/fetch timing) can't hide behind the in-memory double.
///
/// A fixed instant and fixed-timezone calendar keep these deterministic
/// regardless of the machine running them, matching B's convention.
private let referenceDate = Date(timeIntervalSince1970: 1_704_110_400) // 2024-01-01 12:00:00 UTC

private func makeCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private let calendar = makeCalendar()

private func makePlan(target: Int) -> TaperPlan {
    TaperPlan(anchorValue: Double(target), anchorDate: calendar.startOfDay(for: referenceDate),
              weeklyReductionRate: 0, floorTarget: 1)
}

@MainActor
final class TodayIntegrationTests: XCTestCase {

    /// A fresh file-backed SwiftData container per test, cleaned up after —
    /// same pattern as `PuffStoreTests.testSwiftDataPersistenceSurvivesANewContainerOverTheSameFile`,
    /// so a genuinely new `ModelContainer` opens the SAME on-disk file
    /// rather than reusing a live in-memory instance.
    private func makeFileBackedContainer() throws -> (url: URL, makeContainer: () throws -> ModelContainer) {
        let schema = Schema([PuffEntryModel.self])
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("today-integration-\(UUID().uuidString).store")
        let configuration = ModelConfiguration(schema: schema, url: url)
        return (url, { try ModelContainer(for: schema, configurations: [configuration]) })
    }

    // MARK: One-tap / batch logging through the real store

    func testOneTapLoggingViaSwiftDataBackedStateRaisesCountByOne() throws {
        let (url, makeContainer) = try makeFileBackedContainer()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SwiftDataPuffStore(container: try makeContainer())
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        state.logSingle()

        XCTAssertEqual(state.snapshot.count, 1)
        XCTAssertFalse(state.snapshot.containsEstimates, "+1 is an exact count, never an estimate")
        let persisted = try store.allEntries()
        XCTAssertEqual(persisted.count, 1)
        XCTAssertEqual(persisted[0].count, 1)
        XCTAssertFalse(persisted[0].isEstimate)
    }

    func testBatchLoggingViaSwiftDataBackedStateRaisesCountByFive() throws {
        let (url, makeContainer) = try makeFileBackedContainer()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SwiftDataPuffStore(container: try makeContainer())
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        state.logBatch()

        XCTAssertEqual(state.snapshot.count, 5)
        XCTAssertTrue(state.snapshot.containsEstimates, "+5 always writes isEstimate = true")
        let persisted = try store.allEntries()
        XCTAssertEqual(persisted.count, 1)
        XCTAssertEqual(persisted[0].count, 5)
        XCTAssertTrue(persisted[0].isEstimate)
    }

    // MARK: Double-tap protection is undo-based, not debounced — both halves

    /// Contract, `docs/phase-3-api-contract.md` §"Scope decisions": "Two
    /// rapid taps ALWAYS register two puffs ... Accidental doubles are
    /// reversed by the undo affordance. No debounce, no dropped taps." A
    /// debounce that coalesced the second tap would be a DEFECT, not a fix
    /// — this test asserts both halves of that settled behaviour in one
    /// place: the raw double-log (no coalescing) AND the undo recovery path
    /// that is the actual accidental-double-tap fix.
    func testDoubleTapIsUndoBasedNotDebounced() throws {
        let (url, makeContainer) = try makeFileBackedContainer()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SwiftDataPuffStore(container: try makeContainer())
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        // Half 1: two rapid taps are NOT debounced — both register.
        state.logSingle()
        state.logSingle()
        XCTAssertEqual(state.snapshot.count, 2, "no debounce: two calls must register as two puffs")
        XCTAssertEqual(try store.allEntries().count, 2)

        // Half 2: a single undo reverses exactly the accidental second tap.
        XCTAssertTrue(state.snapshot.canUndo)
        state.undo()
        XCTAssertEqual(state.snapshot.count, 1, "undo removes only the most recent entry")
        XCTAssertEqual(try store.allEntries().count, 1)
    }

    // MARK: Undo availability transitions

    func testUndoAvailabilityTransitions() throws {
        let (url, makeContainer) = try makeFileBackedContainer()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SwiftDataPuffStore(container: try makeContainer())
        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        // Fresh state: nothing logged this session.
        XCTAssertFalse(state.snapshot.canUndo, "canUndo is false on a fresh state")

        // Available after a log.
        state.logSingle()
        XCTAssertTrue(state.snapshot.canUndo, "canUndo is true immediately after a log")

        // Unavailable after undo.
        state.undo()
        XCTAssertFalse(state.snapshot.canUndo, "canUndo is false after undo")

        // clearUndo leaves the entry but drops canUndo.
        state.logSingle()
        XCTAssertTrue(state.snapshot.canUndo)
        let countBeforeClear = state.snapshot.count
        state.clearUndo()
        XCTAssertFalse(state.snapshot.canUndo, "clearUndo drops canUndo")
        XCTAssertEqual(state.snapshot.count, countBeforeClear, "clearUndo must not remove the entry")
        XCTAssertEqual(try store.allEntries().count, 1)
    }

    // MARK: Persistence across relaunch, at the TodayState level

    /// B's `PuffStoreTests.testSwiftDataPersistenceSurvivesANewContainerOverTheSameFile`
    /// proves the raw store round-trips through a brand-new `ModelContainer`
    /// over the same file. This test proves the same thing one layer up —
    /// through `TodayState`, the object the app actually talks to — so a
    /// defect specific to how `TodayState` recomputes its snapshot on a cold
    /// start (as opposed to the bare store) would also be caught here.
    func testPersistenceAcrossRelaunchThroughTodayState() throws {
        let (url, makeContainer) = try makeFileBackedContainer()
        defer { try? FileManager.default.removeItem(at: url) }
        let plan = makePlan(target: 20)

        // "First launch": log two entries and quit.
        do {
            let store = SwiftDataPuffStore(container: try makeContainer())
            let state = TodayState(store: store, plan: plan, targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)
            state.logSingle()
            state.logBatch()
            XCTAssertEqual(state.snapshot.count, 6)
        }

        // "Relaunch": a brand-new store AND a brand-new TodayState, over the
        // same on-disk file, with no undo pointer carried over (matches the
        // contract: "On relaunch, canUndo == false until something is
        // logged this session").
        let reopenedStore = SwiftDataPuffStore(container: try makeContainer())
        let reopenedState = TodayState(store: reopenedStore, plan: plan, targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        XCTAssertEqual(reopenedState.snapshot.count, 6, "entries survive a cold relaunch over the same file")
        XCTAssertTrue(reopenedState.snapshot.containsEstimates, "the +5 entry's isEstimate flag survives too")
        XCTAssertFalse(reopenedState.snapshot.canUndo, "a fresh session has nothing to undo, even though history exists")
    }

    // MARK: Unlogged days are gaps, not stored zero rows

    /// Contract, B3: "Unlogged days are never stored as zero. Absence of
    /// entries for a day means no rows for that day ... A day with no
    /// entries yields count == 0, status == .empty, which is a distinct
    /// CLAIM from a logged zero." This exercises that distinction end to
    /// end through the real store: a day nobody touched returns an empty
    /// array (a gap), which is a different fact from a day that was
    /// explicitly logged and happens to sum to zero — the latter would
    /// still be a rows-exist case, only reachable if something actually
    /// wrote a row for that day.
    func testUnloggedDayIsAGapNotAStoredZeroRow() throws {
        let (url, makeContainer) = try makeFileBackedContainer()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SwiftDataPuffStore(container: try makeContainer())

        // Log only yesterday; today is never touched.
        let yesterday = calendar.date(byAdding: .day, value: -1, to: referenceDate)!
        try store.append(PuffEntry(timestamp: yesterday, count: 3, isEstimate: false))

        let state = TodayState(store: store, plan: makePlan(target: 20), targetStore: InMemoryDailyTargetStore(), clock: { referenceDate }, calendar: calendar)

        // No rows at all for today — a true gap, not a zero-count row.
        XCTAssertEqual(try store.entries(onDayOf: referenceDate, calendar: calendar), [],
                       "an unlogged day has literally no rows")
        XCTAssertEqual(state.snapshot.count, 0)
        XCTAssertEqual(state.snapshot.status, .empty)

        // The store never wrote a placeholder for today; only yesterday's
        // real entry exists on disk.
        XCTAssertEqual(try store.allEntries().count, 1, "only the explicitly logged day has a row")
    }
}

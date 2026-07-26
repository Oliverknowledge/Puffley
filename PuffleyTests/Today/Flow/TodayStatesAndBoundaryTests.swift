import XCTest
@testable import Puffley

/// Coverage for the five `TodayStatus` cases and the near-limit boundary,
/// driven through `TodayState.preview(status:)` — the same factory Agent A's
/// `#Preview`s and `TodayView` snapshot tests use to render every state
/// without a store.
///
/// B's `TodayStateTests.testStatusThresholdsAtTarget100` (and the small
/// target variant) already prove the underlying integer arithmetic — that
/// `nearLimit` fires at `5*count >= 4*target` and not a float approximation
/// — by constructing `TodayState` directly over an `InMemoryPuffStore`.
/// This file complements rather than repeats that: it verifies `preview(...)`
/// itself (the public surface Agent A actually depends on) produces the
/// requested status AND the full derived snapshot — `count`, `target`,
/// `remaining`, `nextTarget` — consistently, and separately re-confirms the
/// 80%-not-79% boundary specifically via `preview`'s `count:`/`target:`
/// override parameters, which B's test never exercises.
@MainActor
final class TodayStatesAndBoundaryTests: XCTestCase {

    // MARK: All five states — full derived snapshot, not just `status`

    func testAllFiveStatesDeriveAConsistentSnapshot() {
        let target = 20
        for status: TodayStatus in [.empty, .normal, .nearLimit, .atLimit, .overLimit] {
            let state = TodayState.preview(status: status, target: target)
            let snapshot = state.snapshot

            XCTAssertEqual(snapshot.status, status, "\(status)")
            XCTAssertEqual(snapshot.target, target, "\(status): preview's requested target must be preserved")
            XCTAssertEqual(snapshot.remaining, snapshot.target - snapshot.count,
                           "\(status): remaining is always target - count, signed")

            switch status {
            case .empty:
                XCTAssertEqual(snapshot.count, 0)
            case .normal:
                XCTAssertGreaterThan(snapshot.count, 0)
                XCTAssertLessThan(5 * snapshot.count, 4 * snapshot.target, "\(status): must sit below the 80% threshold")
            case .nearLimit:
                XCTAssertGreaterThanOrEqual(5 * snapshot.count, 4 * snapshot.target, "\(status): must be at/above 80%")
                XCTAssertLessThan(snapshot.count, snapshot.target, "\(status): must still be strictly below target")
            case .atLimit:
                XCTAssertEqual(snapshot.count, snapshot.target)
            case .overLimit:
                XCTAssertGreaterThan(snapshot.count, snapshot.target)
            }

            // `nextTarget` must match a direct curve evaluation for
            // tomorrow, over the same anchor `preview` builds — not just
            // "some number".
            let plan = TaperPlan(anchorValue: Double(target),
                                 anchorDate: Calendar.current.startOfDay(for: Date()),
                                 weeklyReductionRate: TaperPace.standard.weeklyReductionRate,
                                 floorTarget: 1)
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
            let expectedNextTarget = TaperCurve.curveTarget(on: tomorrow, plan: plan, calendar: .current)
            XCTAssertEqual(snapshot.nextTarget, expectedNextTarget, "\(status): nextTarget must be curveTarget(tomorrow)")
        }
    }

    // MARK: Near-limit boundary — fires at 80%, not 79% — via preview(...)

    func testNearLimitBoundaryViaPreviewFiresAt80NotAt79() {
        // preview's explicit count:/target: overrides let this drive the
        // exact same boundary B verified directly on TodayState, but
        // through the factory Agent A's views actually call.
        let below = TodayState.preview(status: .normal, count: 79, target: 100)
        XCTAssertEqual(below.snapshot.status, .normal, "79% must not trip nearLimit")

        let atThreshold = TodayState.preview(status: .normal, count: 80, target: 100)
        XCTAssertEqual(atThreshold.snapshot.status, .nearLimit, "80% must trip nearLimit exactly at the boundary")

        let atLimit = TodayState.preview(status: .normal, count: 100, target: 100)
        XCTAssertEqual(atLimit.snapshot.status, .atLimit)

        let over = TodayState.preview(status: .normal, count: 101, target: 100)
        XCTAssertEqual(over.snapshot.status, .overLimit)
    }

    // MARK: Undo wiring on the preview factory (used by A's "with undo pill" preview)

    func testPreviewCanUndoWiresACanUndoTrueSnapshotAcrossAllNonEmptyStates() {
        for status: TodayStatus in [.normal, .nearLimit, .atLimit, .overLimit] {
            let state = TodayState.preview(status: status, canUndo: true)
            XCTAssertTrue(state.snapshot.canUndo, "\(status): canUndo: true must be reflected in the snapshot")
        }
    }
}

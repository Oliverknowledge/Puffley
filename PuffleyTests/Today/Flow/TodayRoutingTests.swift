import XCTest
import SwiftData
@testable import Puffley

/// Routing coverage: onboarding-not-complete -> onboarding, complete ->
/// Today.
///
/// **Limitation, stated plainly:** `RootRouter` (`Puffley/PuffleyApp.swift`)
/// is orchestrator-owned and this agent may not edit that file. Its
/// `resolve(using:)` is `private`, and `start()`/`refresh()` only ever
/// build a store internally (`SwiftDataOnboardingStore.makeDefaultContainer()`)
/// — there is no seam to inject a fake `OnboardingStore`, and the `#if
/// DEBUG` launch-argument hooks read `ProcessInfo.processInfo.arguments` of
/// the TEST process, which isn't something this test can override. So
/// `RootRouter` itself is not reachable from a unit test without touching
/// the file this agent doesn't own.
///
/// What follows instead drives the exact decision `RootRouter.resolve(using:)`
/// makes, one level down, against `OnboardingStore.loadIsComplete()` /
/// `loadPlan()` — the real seam `RootRouter` reads — and against the real
/// `SwiftDataOnboardingStore` + `SwiftDataPuffStore` types it actually
/// constructs. It proves the routing DECISION is correct at the store
/// level; it does not exercise `RootRouter`'s own switch statement.
@MainActor
final class TodayRoutingTests: XCTestCase {

    private func makeOnboardingStore() throws -> SwiftDataOnboardingStore {
        let schema = Schema([OnboardingRecord.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        return SwiftDataOnboardingStore(container: container)
    }

    /// Mirrors `RootRouter.resolve(using:)`'s branching, at the store level,
    /// so this test documents the exact decision without duplicating
    /// `RootRouter`'s implementation.
    private enum RouteDecision: Equatable {
        case onboarding
        case today
        case failed
    }

    private func decideRoute(using store: OnboardingStore) throws -> RouteDecision {
        guard try store.loadIsComplete() else { return .onboarding }
        guard try store.loadPlan() != nil else { return .failed }
        return .today
    }

    func testIncompleteOnboardingRoutesToOnboarding() throws {
        let store = try makeOnboardingStore()
        XCTAssertFalse(try store.loadIsComplete(), "a fresh store starts incomplete")

        XCTAssertEqual(try decideRoute(using: store), .onboarding)
    }

    func testCompleteOnboardingWithAPlanRoutesToTodayBuiltFromThePlan() throws {
        let store = try makeOnboardingStore()
        let plan = TaperPlan(anchorValue: 40, anchorDate: Calendar.current.startOfDay(for: Date()),
                             weeklyReductionRate: TaperPace.standard.weeklyReductionRate, floorTarget: 1)
        try store.save(plan: plan, baseline: 40, pace: .standard)
        try store.markComplete()

        XCTAssertEqual(try decideRoute(using: store), .today)

        // The real path RootRouter takes once routed to .today: build
        // TodayState from the loaded plan plus a fresh SwiftDataPuffStore,
        // per PuffleyApp.swift's `resolve(using:)`.
        let loadedPlan = try store.loadPlan()
        XCTAssertNotNil(loadedPlan)
        let puffSchema = Schema([PuffEntryModel.self])
        let puffConfiguration = ModelConfiguration(schema: puffSchema, isStoredInMemoryOnly: true)
        let puffContainer = try ModelContainer(for: puffSchema, configurations: [puffConfiguration])
        let puffStore = SwiftDataPuffStore(container: puffContainer)
        let todayState = TodayState(store: puffStore, plan: loadedPlan!, targetStore: InMemoryDailyTargetStore())

        XCTAssertEqual(todayState.snapshot.status, .empty, "a freshly routed Today, no entries yet")
        XCTAssertFalse(todayState.snapshot.canUndo)
    }

    func testOnboardingCompleteButNoPlanIsARoutingFailureCase() throws {
        // Defensive: loadIsComplete() true with no plan should never happen
        // through the real save()/markComplete() path (markComplete throws
        // without a saved plan first), but RootRouter still guards it and
        // falls back to .failed rather than crashing. This test only
        // confirms the guard condition itself is meaningful at the store
        // level: an incomplete store never claims to have a plan.
        let store = try makeOnboardingStore()
        XCTAssertNil(try store.loadPlan(), "an incomplete store must not surface a plan")
    }
}

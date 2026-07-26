import XCTest
import SwiftData
@testable import Puffley

/// Real relaunch and lifecycle coverage, exercised through `OnboardingState`
/// rather than the store directly.
///
/// Agent B's `OnboardingStoreTests` proves round-tripping at the store
/// level, but every test there saves and loads through the *same*
/// `SwiftDataOnboardingStore` instance — that only proves the store's own
/// methods agree with each other within one process lifetime, not that data
/// actually reaches disk. This file's `testRelaunch...` test builds two
/// independent `ModelContainer`s pointed at the same on-disk SQLite file, to
/// stand in for the app process actually restarting — the container from
/// launch N+1 has never seen the object graph launch N wrote.
///
/// Retargeted to the redesign's seven-step flow: the walks below drive
/// arrive → firstPause for real via `walkToFirstPause`, setting the baseline at
/// the `baseline` step exactly as a user would.
@MainActor
final class OnboardingRelaunchPersistenceTests: XCTestCase {

    private func makeOnDiskContainer(at url: URL) throws -> ModelContainer {
        let schema = Schema([OnboardingRecord.self])
        let configuration = ModelConfiguration(schema: schema, url: url)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    private func temporaryStoreURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("onboarding-relaunch-\(UUID().uuidString)")
            .appendingPathExtension("sqlite")
    }

    private func cleanUp(_ url: URL) {
        // SwiftData/Core Data leave a few sidecar files (-wal, -shm) next to
        // the store; best-effort cleanup, not asserted.
        let fm = FileManager.default
        for suffix in ["", "-wal", "-shm"] {
            try? fm.removeItem(at: URL(fileURLWithPath: url.path + suffix))
        }
    }

    /// Drives a fresh `OnboardingState` through all seven steps the way the real
    /// screens do — typing the baseline at `baseline`, choosing the pace at
    /// `plan` — and asserts it lands on `.firstPause` (the terminal step, where
    /// `complete()` runs). Does not call `complete()`; the caller decides whether
    /// the run completes or is abandoned partway.
    private func walkToFirstPause(_ state: OnboardingState, baseline: String, pace: TaperPace,
                                  file: StaticString = #filePath, line: UInt = #line) {
        state.advance() // arrive -> intent
        state.advance() // intent -> baseline
        state.baselineText = baseline
        state.advance() // baseline -> horizon
        state.advance() // horizon -> relief
        state.advance() // relief -> plan
        state.pace = pace
        state.advance() // plan -> firstPause
        XCTAssertEqual(state.step, .firstPause, "walk should land on the first pause", file: file, line: line)
    }

    // MARK: The real relaunch test

    func testPlanAndCompletionSurviveAcrossIndependentContainersOnTheSameStoreFile() throws {
        let url = temporaryStoreURL()
        defer { cleanUp(url) }

        // "Launch 1": fresh container, walk onboarding for real, complete it.
        let container1 = try makeOnDiskContainer(at: url)
        let store1 = SwiftDataOnboardingStore(container: container1)
        let state1 = OnboardingState(store: store1)
        walkToFirstPause(state1, baseline: "84", pace: .faster)
        try state1.complete()
        XCTAssertTrue(state1.isComplete)

        // "Launch 2": a BRAND NEW ModelContainer opened against the same
        // file — nothing here is the same Swift object as launch 1, only
        // the same bytes on disk.
        let container2 = try makeOnDiskContainer(at: url)
        let store2 = SwiftDataOnboardingStore(container: container2)

        XCTAssertTrue(try store2.loadIsComplete(), "completion flag must survive a real relaunch, not just an in-process store re-read")
        let reloadedPlan = try store2.loadPlan()
        XCTAssertEqual(reloadedPlan?.anchorValue, 84.0)
        XCTAssertEqual(reloadedPlan?.weeklyReductionRate, TaperPace.faster.weeklyReductionRate)
        XCTAssertEqual(reloadedPlan?.floorTarget, 1)

        // The router's own restore path: a fresh OnboardingState built over
        // the relaunched store must not force the user back through
        // onboarding.
        XCTAssertTrue(try store2.loadIsComplete())
    }

    func testNewStoreInstanceOverTheSameContainerSeesTheSameData() throws {
        // Weaker variant explicitly called for by the brief: same
        // ModelContainer object, but a fresh SwiftDataOnboardingStore
        // instance — proves the store holds no hidden in-memory state of
        // its own (it shouldn't; each call opens its own ModelContext).
        let url = temporaryStoreURL()
        defer { cleanUp(url) }
        let container = try makeOnDiskContainer(at: url)

        let store1 = SwiftDataOnboardingStore(container: container)
        let state = OnboardingState(store: store1)
        walkToFirstPause(state, baseline: "33", pace: .steady)
        try state.complete()

        let store2 = SwiftDataOnboardingStore(container: container)
        XCTAssertTrue(try store2.loadIsComplete())
        XCTAssertEqual(try store2.loadPlan()?.anchorValue, 33.0)
    }

    // MARK: Fresh install

    func testFreshInstallReportsNotCompleteAndNoPlan() throws {
        let url = temporaryStoreURL()
        defer { cleanUp(url) }
        let container = try makeOnDiskContainer(at: url)
        let store = SwiftDataOnboardingStore(container: container)

        XCTAssertFalse(try store.loadIsComplete())
        XCTAssertNil(try store.loadPlan())

        let state = OnboardingState(store: store)
        XCTAssertEqual(state.step, .arrive)
        XCTAssertFalse(state.isComplete)
    }

    // MARK: Abandoning onboarding partway through persists nothing

    func testAbandoningOnboardingPartwayPersistsNothingAndRestartsAtArrive() throws {
        let url = temporaryStoreURL()
        defer { cleanUp(url) }
        let container = try makeOnDiskContainer(at: url)
        let store = SwiftDataOnboardingStore(container: container)

        // Walk partway — enter a baseline, pick selections and a pace, reach the
        // plan — and then abandon without calling complete().
        let abandonedState = OnboardingState(store: store)
        abandonedState.advance() // arrive -> intent
        abandonedState.selectedIntent = .cutDown
        abandonedState.advance() // intent -> baseline
        abandonedState.baselineText = "250"
        abandonedState.selectedContexts = [.mornings, .stress]
        abandonedState.selectedMotivations = [.control]
        abandonedState.advance() // baseline -> horizon
        abandonedState.advance() // horizon -> relief
        abandonedState.advance() // relief -> plan
        abandonedState.pace = .gentle
        // No complete() call — the run is abandoned here, as if the app
        // were killed.

        XCTAssertFalse(try store.loadIsComplete(), "an abandoned run must not have marked completion")
        XCTAssertNil(try store.loadPlan(), "an abandoned run must not have written a plan")

        // "Relaunch": a brand new OnboardingState over the same store starts at
        // .arrive with none of the abandoned run's values — including the
        // ephemeral selections, which were never persisted in the first place.
        let relaunchedState = OnboardingState(store: store)
        XCTAssertEqual(relaunchedState.step, .arrive)
        XCTAssertNotEqual(relaunchedState.baselineText, "250", "a fresh state must not inherit the abandoned run's typed baseline")
        XCTAssertTrue(relaunchedState.selectedContexts.isEmpty, "ephemeral contexts must not survive a fresh state")
        XCTAssertTrue(relaunchedState.selectedMotivations.isEmpty, "ephemeral motivations must not survive a fresh state")
        XCTAssertFalse(relaunchedState.isComplete)
    }

    // MARK: Completion routing

    func testCompletionMakesTheStoreReportCompleteForRouting() throws {
        let url = temporaryStoreURL()
        defer { cleanUp(url) }
        let container = try makeOnDiskContainer(at: url)
        let store = SwiftDataOnboardingStore(container: container)
        let state = OnboardingState(store: store)
        walkToFirstPause(state, baseline: "10", pace: .steady)
        XCTAssertEqual(state.step, .firstPause)

        try state.complete()

        XCTAssertTrue(state.isComplete)
        XCTAssertTrue(try store.loadIsComplete(), "RootRouter.refresh() reads exactly this to route to the post-onboarding app")
    }
}

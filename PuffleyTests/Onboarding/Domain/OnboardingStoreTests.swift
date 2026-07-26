import XCTest
import SwiftData
@testable import Puffley

/// Round-trip and restore-on-relaunch behaviour, run against both
/// conforming stores so the two implementations can't drift apart.
final class OnboardingStoreTests: XCTestCase {

    private func makeSwiftDataStore() throws -> SwiftDataOnboardingStore {
        let schema = Schema([OnboardingRecord.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        return SwiftDataOnboardingStore(container: container)
    }

    private func allStores() throws -> [(name: String, store: OnboardingStore)] {
        [
            ("InMemory", InMemoryOnboardingStore()),
            ("SwiftData", try makeSwiftDataStore()),
        ]
    }

    func testIncompleteOnboardingLoadsNoPlan() throws {
        for (name, store) in try allStores() {
            XCTAssertNil(try store.loadPlan(), name)
            XCTAssertFalse(try store.loadIsComplete(), name)
        }
    }

    func testSaveWithoutMarkCompleteStillLoadsNoPlan() throws {
        for (name, store) in try allStores() {
            let plan = TaperPlan(anchorValue: 60, anchorDate: Date(), weeklyReductionRate: 0.10, floorTarget: 1)
            try store.save(plan: plan, baseline: 60, pace: .steady)
            XCTAssertNil(try store.loadPlan(), name)
            XCTAssertFalse(try store.loadIsComplete(), name)
        }
    }

    func testSaveThenMarkCompleteRoundTripsAnEqualPlan() throws {
        for (name, store) in try allStores() {
            let anchorDate = Calendar.current.startOfDay(for: Date())
            let plan = TaperPlan(anchorValue: 137, anchorDate: anchorDate, weeklyReductionRate: 0.05, floorTarget: 1)

            try store.save(plan: plan, baseline: 137, pace: .gentle)
            try store.markComplete()

            XCTAssertEqual(try store.loadPlan(), plan, name)
            XCTAssertTrue(try store.loadIsComplete(), name)
        }
    }

    func testMarkCompleteWithoutASavedPlanThrows() throws {
        for (name, store) in try allStores() {
            XCTAssertThrowsError(try store.markComplete(), name)
        }
    }

    func testSecondSaveOverwritesTheFirst() throws {
        for (name, store) in try allStores() {
            let first = TaperPlan(anchorValue: 60, anchorDate: Date(), weeklyReductionRate: 0.10, floorTarget: 1)
            let second = TaperPlan(anchorValue: 40, anchorDate: Date(), weeklyReductionRate: 0.05, floorTarget: 1)

            try store.save(plan: first, baseline: 60, pace: .steady)
            try store.save(plan: second, baseline: 40, pace: .gentle)
            try store.markComplete()

            XCTAssertEqual(try store.loadPlan(), second, name)
        }
    }
}

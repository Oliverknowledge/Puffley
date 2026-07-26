import XCTest
import SwiftData
@testable import Puffley

/// End-to-end regression for the release-blocking onboarding-completion crash.
///
/// The crash: completing onboarding routes to `RootTabView`, whose `.task`
/// eagerly builds `ProgressState`; with a same-day anchor and an empty history,
/// `ProgressAnalytics.report` walked pre-anchor days through `resolveTarget`,
/// whose debug assertion trapped. This exercises the real stack — real
/// `OnboardingState.complete()`, real file-backed SwiftData stores, real
/// `TodayState`/`ProgressState` construction — end to end, and across a relaunch
/// (new containers over the same store files).
@MainActor
final class FreshOnboardingToTodayRelaunchTests: XCTestCase {

    func testCleanInstallCompletionBuildsTodayAndProgressAndSurvivesRelaunch() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fresh-onboarding-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // --- Clean install: complete onboarding for real ---
        let onboarding1 = try Self.onboardingStore(in: dir)
        let flow = OnboardingState(store: onboarding1)
        flow.baselineText = "60"
        flow.pace = .steady
        try flow.complete()
        XCTAssertTrue(flow.isComplete)

        // Saved profile and plan.
        XCTAssertTrue(try onboarding1.loadIsComplete())
        let plan1 = try XCTUnwrap(try onboarding1.loadPlan())
        XCTAssertEqual(plan1.anchorValue, 60)
        XCTAssertEqual(plan1.weeklyReductionRate, TaperPace.steady.weeklyReductionRate)

        // Transition to Today: constructing TodayState computes today's snapshot
        // (materialising today's record) — must not crash.
        let puff1 = try Self.puffStore(in: dir)
        let target1 = try Self.targetStore(in: dir)
        let today1 = TodayState(store: puff1, plan: plan1, targetStore: target1)
        XCTAssertEqual(today1.snapshot.target, 60, "day-0 target equals the baseline")

        // Build Progress — the exact crash site — with the fresh anchor. Its
        // init computes the 14-day report over pre-anchor days; must not trap.
        let progress1 = ProgressState(puffStore: puff1, targetStore: target1, plan: plan1)
        XCTAssertEqual(progress1.report.days.count, 14)

        // --- Relaunch: brand-new containers over the SAME store files ---
        let onboarding2 = try Self.onboardingStore(in: dir)
        XCTAssertTrue(try onboarding2.loadIsComplete(), "completion survives relaunch")
        let plan2 = try XCTUnwrap(try onboarding2.loadPlan())
        XCTAssertEqual(plan2, plan1, "the saved plan survives relaunch byte-identical")

        let puff2 = try Self.puffStore(in: dir)
        let target2 = try Self.targetStore(in: dir)
        let today2 = TodayState(store: puff2, plan: plan2, targetStore: target2)
        XCTAssertEqual(today2.snapshot.target, 60, "Today loads after relaunch without crash")
        let progress2 = ProgressState(puffStore: puff2, targetStore: target2, plan: plan2)
        XCTAssertEqual(progress2.report.days.count, 14, "Progress builds after relaunch without crash")
    }

    // MARK: - File-backed store factories (distinct files, mirroring the app)

    private static func container(_ types: [any PersistentModel.Type], _ url: URL) throws -> ModelContainer {
        let schema = Schema(types)
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
    }

    private static func onboardingStore(in dir: URL) throws -> SwiftDataOnboardingStore {
        SwiftDataOnboardingStore(container: try container([OnboardingRecord.self], dir.appendingPathComponent("onboarding.store")))
    }

    private static func puffStore(in dir: URL) throws -> SwiftDataPuffStore {
        SwiftDataPuffStore(container: try container([PuffEntryModel.self], dir.appendingPathComponent("puffs.store")))
    }

    private static func targetStore(in dir: URL) throws -> SwiftDataDailyTargetStore {
        SwiftDataDailyTargetStore(container: try container([DailyTargetRecordModel.self], dir.appendingPathComponent("targets.store")))
    }
}

import XCTest
@testable import Puffley

/// Preparation now consumes the shared model: a strong learned high-risk context
/// (from real-world episodes) overrides the engine's craving-log window and
/// explains why. These pin that precedence — and that nothing changes when there
/// is no strong shared context (so the frozen recovery behaviour is preserved).
final class PreparationPlannerTests: XCTestCase {

    private let engineWindow = RiskWindow(startHour: 20, endHour: 22, eventCount: 5,
                                          distinctDays: 4, runnerUpCount: 1)
    private var engineInsight: RecoveryInsight {
        RecoveryInsight(riskWindow: engineWindow, confidence: .insufficient,
                        loggingConsistency: .unknown, dataState: .empty, comparison: nil, evidence: .empty)
    }
    private func context(_ confidence: RecoveryConfidence, place: String = "work",
                         start: Int = 16, end: Int = 18, evidence: [String] = ["ep1", "ep2"]) -> HighRiskContext {
        HighRiskContext(placeLabel: place, startHour: start, endHour: end,
                        confidence: confidence, supportingEvidenceIDs: evidence)
    }

    func testNoSharedContextUsesEngineWindow() {
        let plan = PreparationPlanner.plan(insight: engineInsight, sharedContext: nil)
        XCTAssertEqual(plan.effectiveWindow, engineWindow)
        XCTAssertNil(plan.changeReason)
        XCTAssertEqual(plan.source, .engine)
    }

    func testStrongSharedContextOverridesWithReasonAndEvidence() {
        let plan = PreparationPlanner.plan(insight: engineInsight, sharedContext: context(.high))
        XCTAssertEqual(plan.effectiveWindow?.startHour, 16, "the learned window pre-arms earlier")
        XCTAssertEqual(plan.source, .sharedModel)
        XCTAssertEqual(plan.evidenceIDs, ["ep1", "ep2"], "the change is grounded in real episodes")
        XCTAssertNotNil(plan.changeReason)
        XCTAssertTrue(plan.changeReason!.contains("This plan changed because"))
        XCTAssertTrue(plan.changeReason!.contains("work"))
    }

    func testWeakSharedContextFallsBackToEngine() {
        let plan = PreparationPlanner.plan(insight: engineInsight, sharedContext: context(.low))
        XCTAssertEqual(plan.effectiveWindow, engineWindow)
        XCTAssertEqual(plan.source, .engine)
        XCTAssertNil(plan.changeReason)
    }

    func testSharedContextFiresEvenWithNoEngineWindow() {
        // The loop learned a window before the craving log alone would produce one.
        let noWindow = RecoveryInsight.empty
        let plan = PreparationPlanner.plan(insight: noWindow, sharedContext: context(.medium))
        XCTAssertNotNil(plan.effectiveWindow, "agent-learned window pre-arms without craving-log support")
        XCTAssertEqual(plan.source, .sharedModel)
    }

    // MARK: RecoveryState actually consumes it

    @MainActor
    func testRecoveryStatePreparationPlanReflectsSharedWindow() {
        let state = RecoveryState.preview(.empty)   // engine has no window
        XCTAssertNil(state.preparationPlan.effectiveWindow, "no engine window, no shared context yet")

        state.sharedContextProvider = { HighRiskContext(placeLabel: "work", startHour: 16, endHour: 18,
                                                        confidence: .high, supportingEvidenceIDs: ["ep1"]) }
        XCTAssertEqual(state.preparationPlan.effectiveWindow?.startHour, 16,
                       "Preparation now pre-arms against the learned window")
        XCTAssertNotNil(state.planChangeReason)
    }
}

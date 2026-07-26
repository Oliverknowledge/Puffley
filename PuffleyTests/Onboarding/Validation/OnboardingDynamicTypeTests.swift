import XCTest
import SwiftUI
@testable import Puffley

/// `docs/ui-spec-v2.md` §11 requires every screen to handle Dynamic Type to
/// accessibility XXL without horizontal clipping. Same `sizeThatFits(in:)`
/// technique as `OnboardingOverflowVerificationTests`, with
/// `.environment(\.dynamicTypeSize, …)` applied to the hosted view — width
/// must still fit the proposed 320pt (iPhone SE) even once every label has
/// grown to its largest supported Dynamic Type size.
///
/// This does not assert on height: at XXL, screens are expected to grow taller
/// and rely on `OnboardingScaffold`'s `ScrollView` (per its own doc comment) —
/// only unbounded *width* growth is a defect.
///
/// Retargeted to the ten-step v2 flow.
@MainActor
final class OnboardingDynamicTypeTests: XCTestCase {

    private let width: CGFloat = 320

    /// Asserts real accessibility-size behaviour: at both the largest standard
    /// size (`.xxxLarge`) and the largest accessibility size
    /// (`.accessibility5`), each onboarding screen's content must still fit the
    /// 320pt width — vertical growth is expected and absorbed by
    /// `OnboardingScaffold`'s `ScrollView`; horizontal overflow is the defect.
    private func assertFitsAtXXL(_ view: some View, name: String, file: StaticString = #filePath, line: UInt = #line) {
        for size: DynamicTypeSize in [.xxxLarge, .accessibility5] {
            let host = UIHostingController(rootView: AnyView(view.environment(\.dynamicTypeSize, size)))
            let fitSize = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
            XCTAssertLessThanOrEqual(
                fitSize.width, width + 1,
                "\(name) at \(size): ideal width (\(fitSize.width)pt) exceeds the \(width)pt it was proposed",
                file: file, line: line
            )
        }
    }

    func testArriveFitsAtXXL() {
        assertFitsAtXXL(ArriveStepView(state: .preview(step: .arrive)), name: "Arrive")
    }

    func testIntentFitsAtXXL() {
        assertFitsAtXXL(IntentStepView(state: .preview(step: .intent, intent: .cutDown)), name: "Intent (selected)")
    }

    func testBaselineFitsAtXXL() {
        assertFitsAtXXL(BaselineStepView(state: .preview(step: .baseline, baseline: "60")), name: "Baseline (valid)")
    }

    func testBaselineWithInlineErrorFitsAtXXL() {
        assertFitsAtXXL(BaselineStepView(state: .preview(step: .baseline, baseline: "9000")), name: "Baseline (inline error)")
    }

    func testBaselineWithEstimateHelperExpandedFitsAtXXL() {
        let state = OnboardingState.preview(step: .baseline, baseline: "")
        state.isEstimateHelperExpanded = true
        assertFitsAtXXL(BaselineStepView(state: state), name: "Baseline (estimate helper expanded)")
    }

    func testHorizonFitsAtXXL() {
        assertFitsAtXXL(HorizonStepView(state: .preview(step: .horizon, baseline: "60")), name: "Horizon (large numbers)")
    }

    func testReliefFitsAtXXL() {
        assertFitsAtXXL(ReliefStepView(state: .preview(step: .relief, baseline: "60")), name: "Relief")
    }

    func testPlanFitsAtXXL() {
        assertFitsAtXXL(PlanStepView(state: .preview(step: .plan, baseline: "60")), name: "Plan")
    }

    func testFirstPauseFitsAtXXL() {
        assertFitsAtXXL(FirstPauseStepView(state: .preview(step: .firstPause, baseline: "5")), name: "First pause")
    }
}

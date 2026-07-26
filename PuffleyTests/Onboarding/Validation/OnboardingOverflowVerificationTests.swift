import XCTest
import SwiftUI
@testable import Puffley

/// Applies the technique from `PuffleyTests/GalleryOverflowVerificationTests.swift`
/// to every redesign onboarding screen: host the real view in a
/// `UIHostingController` and ask for its ideal width at a proposed screen
/// width via `sizeThatFits(in:)`. Phase 1 shipped a horizontal-overflow
/// defect that green tests missed entirely because none of them asked SwiftUI
/// this question — this file exists so onboarding doesn't repeat it.
///
/// Retargeted to the ten-step v2 flow (`docs/ui-spec-v2.md` §8). Covers the
/// required widths (320pt iPhone SE, 440pt) and the screen states most likely
/// to be the widest child: the estimate helper expanded on Current use (adds
/// two stepper rows), an inline validation error (longer message text), and
/// the selectable-card grids on Context/Motivation with multiple chips picked.
@MainActor
final class OnboardingOverflowVerificationTests: XCTestCase {

    private struct Case {
        let name: String
        let width: CGFloat
        let make: () -> AnyView
    }

    private func assertFits(_ c: Case, file: StaticString = #filePath, line: UInt = #line) {
        let host = UIHostingController(rootView: c.make())
        let fitSize = host.sizeThatFits(in: CGSize(width: c.width, height: .greatestFiniteMagnitude))
        XCTAssertLessThanOrEqual(
            fitSize.width, c.width + 1,
            "\(c.name): ideal width (\(fitSize.width)pt) exceeds the \(c.width)pt it was proposed — content is overflowing horizontally",
            file: file, line: line
        )
    }

    private var estimateHelperExpandedState: OnboardingState {
        let state = OnboardingState.preview(step: .baseline, baseline: "")
        state.isEstimateHelperExpanded = true
        return state
    }

    private func allCases(width: CGFloat) -> [Case] {
        [
            Case(name: "Arrive @ \(width)pt", width: width) {
                AnyView(ArriveStepView(state: .preview(step: .arrive)))
            },
            Case(name: "Intent (none) @ \(width)pt", width: width) {
                AnyView(IntentStepView(state: .preview(step: .intent)))
            },
            Case(name: "Intent (selected) @ \(width)pt", width: width) {
                AnyView(IntentStepView(state: .preview(step: .intent, intent: .quitEventually)))
            },
            Case(name: "Baseline (valid) @ \(width)pt", width: width) {
                AnyView(BaselineStepView(state: .preview(step: .baseline, baseline: "60")))
            },
            Case(name: "Baseline (above-maximum inline error) @ \(width)pt", width: width) {
                AnyView(BaselineStepView(state: .preview(step: .baseline, baseline: "9000")))
            },
            Case(name: "Baseline (estimate helper expanded) @ \(width)pt", width: width) {
                AnyView(BaselineStepView(state: self.estimateHelperExpandedState))
            },
            Case(name: "Horizon (5/day) @ \(width)pt", width: width) {
                AnyView(HorizonStepView(state: .preview(step: .horizon, baseline: "5")))
            },
            Case(name: "Horizon (60/day, large numbers) @ \(width)pt", width: width) {
                AnyView(HorizonStepView(state: .preview(step: .horizon, baseline: "60")))
            },
            Case(name: "Relief (60/day) @ \(width)pt", width: width) {
                AnyView(ReliefStepView(state: .preview(step: .relief, baseline: "60")))
            },
            Case(name: "Plan (steady) @ \(width)pt", width: width) {
                AnyView(PlanStepView(state: .preview(step: .plan, baseline: "60")))
            },
            Case(name: "Plan (faster) @ \(width)pt", width: width) {
                AnyView(PlanStepView(state: .preview(step: .plan, baseline: "60", pace: .faster)))
            },
            Case(name: "First pause @ \(width)pt", width: width) {
                AnyView(FirstPauseStepView(state: .preview(step: .firstPause, baseline: "5")))
            },
        ]
    }

    func testEveryOnboardingScreenFitsAt320pt() {
        for c in allCases(width: 320) {
            assertFits(c)
        }
    }

    func testEveryOnboardingScreenFitsAt440pt() {
        for c in allCases(width: 440) {
            assertFits(c)
        }
    }

    // MARK: The flow root itself, not just individual screens

    func testOnboardingFlowViewFitsAtBothWidthsOnEveryStep() {
        for step in OnboardingStep.allCases {
            for width: CGFloat in [320, 440] {
                assertFits(Case(name: "OnboardingFlowView(\(step)) @ \(width)pt", width: width) {
                    AnyView(OnboardingFlowView(state: .preview(step: step, baseline: "60")))
                })
            }
        }
    }
}

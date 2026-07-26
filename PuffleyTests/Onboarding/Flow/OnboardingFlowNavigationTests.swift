import XCTest
@testable import Puffley

/// Flow-level navigation and validation-gating coverage that complements the
/// isolated unit tests in `OnboardingStateTests.swift` rather than repeating
/// them. Drives the flow the way a screen actually would (typing into
/// `baselineText`, picking a pace, going back and forward again) and asserts
/// entered values survive the round trip, plus a couple of raw boundary strings.
///
/// Retargeted to the redesign's seven steps: arrive → intent → baseline →
/// horizon → relief → plan → firstPause. The reversible head is
/// arrive ↔ intent ↔ baseline; everything from horizon on is forward-only.
@MainActor
final class OnboardingFlowNavigationTests: XCTestCase {

    // MARK: Back navigation preserves entered state

    func testGoBackPreservesEnteredBaselineAndPace() {
        // Pace is chosen on the Plan screen (past a one-way reveal), so a real
        // round trip back to it isn't possible; the value it writes is a plain
        // property that must survive back/forward through the reversible head.
        let state = OnboardingState.preview(step: .arrive)
        state.advance() // -> intent
        state.advance() // -> baseline
        state.baselineText = "77"
        state.pace = .faster

        state.goBack() // -> intent
        XCTAssertEqual(state.step, .intent)

        state.goBack() // -> arrive
        XCTAssertEqual(state.step, .arrive)

        // Walking forward again must still see the preserved values.
        state.advance() // -> intent
        state.advance() // -> baseline
        XCTAssertEqual(state.baselineText, "77", "going back must not clear what was typed")
        XCTAssertEqual(state.pace, .faster, "pace selection must survive a back/forward round trip")
    }

    func testGoBackToBaselineThenForwardKeepsCTAEnabled() {
        // Regression guard: canAdvance is derived from baselineText, so if a
        // back-navigation implementation ever reset the text, the CTA would
        // wrongly disable itself on the way back through Baseline.
        let state = OnboardingState.preview(step: .baseline, baseline: "150")
        state.goBack()
        XCTAssertEqual(state.step, .intent)
        state.advance()
        XCTAssertEqual(state.step, .baseline)
        XCTAssertTrue(state.canAdvance, "baseline entered earlier must still validate after navigating back to it")
    }

    // MARK: Validation gating — boundary strings not covered by BaselineRulesTests

    func testCTAGatingAcrossBoundaryInputs() {
        let blocking = ["", "0", "501", "abc", "6.5", "-3"]
        for raw in blocking {
            let state = OnboardingState.preview(step: .baseline, baseline: raw)
            XCTAssertFalse(state.canAdvance, "canAdvance should be false for baselineText=\"\(raw)\"")
            state.advance()
            XCTAssertEqual(state.step, .baseline, "advance() must be a no-op for baselineText=\"\(raw)\"")
        }

        let passing = ["1", "500", "  60  "]
        for raw in passing {
            let state = OnboardingState.preview(step: .baseline, baseline: raw)
            XCTAssertTrue(state.canAdvance, "canAdvance should be true for baselineText=\"\(raw)\"")
            state.advance()
            XCTAssertEqual(state.step, .horizon, "advance() should proceed for baselineText=\"\(raw)\"")
        }
    }

    // MARK: Taper presets at the state level

    func testAllThreePacesAreSelectableAndDriveTheLivePreview() {
        let state = OnboardingState.preview(step: .plan, baseline: "200")
        var previews: [TaperPace: Int] = [:]
        for pace in TaperPace.allCases {
            state.pace = pace
            previews[pace] = state.fourWeekPreview
        }
        // A faster pace must never project a higher four-week number than a
        // gentler one for the same baseline — this is the live-update behaviour
        // the Plan screen's preview depends on.
        XCTAssertGreaterThan(previews[.gentle]!, previews[.steady]!)
        XCTAssertGreaterThan(previews[.steady]!, previews[.faster]!)
    }

    func testStandardPaceIsSteady() {
        XCTAssertEqual(OnboardingState.preview().pace, .steady)
        XCTAssertEqual(TaperPace.standard, .steady)
    }

    // MARK: No reachable step beyond the first pause

    func testOnboardingHasExactlySevenSteps() {
        XCTAssertEqual(OnboardingStep.allCases.count, 7)
    }

    func testFirstPauseIsTerminalAfterAFullRealDrivenFlow() {
        // Drives the state the way the real screens would, all the way to the
        // first pause, then confirms there is nowhere left to go.
        let state = OnboardingState.preview(step: .arrive, baseline: "")
        state.advance() // intent
        state.selectedIntent = .cutDown
        state.advance() // baseline (no baseline yet, but advancing FROM intent is allowed)
        XCTAssertEqual(state.step, .baseline)
        state.advance() // blocked: no baseline
        XCTAssertEqual(state.step, .baseline)
        state.baselineText = "90"
        state.advance() // horizon
        state.advance() // relief
        state.advance() // plan
        state.pace = .gentle
        state.advance() // firstPause
        XCTAssertEqual(state.step, .firstPause)

        state.advance()
        XCTAssertEqual(state.step, .firstPause, "advance() from .firstPause must be a no-op — no step is reachable past it")
        XCTAssertFalse(state.canGoBack)
    }
}

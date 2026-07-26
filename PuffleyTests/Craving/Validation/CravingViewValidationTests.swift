import XCTest
import SwiftUI
import UIKit
@testable import Puffley

/// UI validation for the reworked craving screens (craving-recommendation contract
/// §13). Complements `CravingOverflowRegressionTests` (which measures no-scroll fit
/// against real SE / 17-Pro device HEIGHTS) by hardening the WIDTH story at the two
/// widths Agent B's previews commit to — **320pt and 440pt** — at the default and
/// the largest standard Dynamic Type size, plus the 3-outcome equal-weight,
/// VoiceOver-label, and Reduce-Motion guarantees at the layer each is testable.
///
/// **What is and isn't unit-testable here (stated, not assumed):** there is no
/// ViewInspector in this target and `@Environment(\.accessibilityReduceMotion)` is
/// a read-only environment value with no setter, so a view's internal
/// accessibility labels and its Reduce-Motion branch cannot be read synchronously
/// from XCTest — those are covered visually in the validation matrix. What this
/// file pins is the deterministic surface a refactor could silently break: the
/// width fit, the state/copy-layer symmetry of the three outcomes, the non-empty
/// denylist-clean copy that becomes every dynamic control's label, and that every
/// screen renders its full meaning at a finite size with no animation running.
@MainActor
final class CravingViewValidationTests: XCTestCase {

    // MARK: - Measurement

    private func naturalFitSize(_ view: AnyView, width: CGFloat) -> CGSize {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
    }

    private let phases: [CravingState.Phase] = [
        .recommendation, .running, .outcome, .escalation, .finalSupport, .talkItThrough, .closed,
    ]

    private func flow(_ phase: CravingState.Phase) -> AnyView {
        if phase == .running {
            return AnyView(CravingFlowView(state: .preview(.running, remaining: 240)))
        }
        return AnyView(CravingFlowView(state: .preview(phase)))
    }

    private func assertNoHorizontalOverflow(_ view: AnyView, width: CGFloat, label: String,
                                            file: StaticString = #filePath, line: UInt = #line) {
        let fit = naturalFitSize(view, width: width)
        XCTAssertLessThanOrEqual(
            fit.width, width + 1,
            "\(label): ideal width \(fit.width)pt exceeds the \(width)pt viewport — horizontal overflow",
            file: file, line: line)
        // A rendered screen must also lay out to a finite, non-zero height.
        XCTAssertTrue(fit.height.isFinite && fit.height > 0,
                      "\(label): screen did not render to a finite non-zero height", file: file, line: line)
    }

    // MARK: - No horizontal overflow at 320pt and 440pt, default + XXL

    func testNoHorizontalOverflowAt320() {
        for phase in phases {
            assertNoHorizontalOverflow(flow(phase), width: 320, label: "\(phase) @ 320pt")
        }
    }

    func testNoHorizontalOverflowAt440() {
        for phase in phases {
            assertNoHorizontalOverflow(flow(phase), width: 440, label: "\(phase) @ 440pt")
        }
    }

    func testNoHorizontalOverflowAt320XXLDynamicType() {
        for phase in phases {
            let wrapped = AnyView(flow(phase).environment(\.dynamicTypeSize, .xxxLarge))
            assertNoHorizontalOverflow(wrapped, width: 320, label: "\(phase) @ 320pt .xxxLarge")
        }
    }

    func testNoHorizontalOverflowAt440XXLDynamicType() {
        for phase in phases {
            let wrapped = AnyView(flow(phase).environment(\.dynamicTypeSize, .xxxLarge))
            assertNoHorizontalOverflow(wrapped, width: 440, label: "\(phase) @ 440pt .xxxLarge")
        }
    }

    /// Proof the width assertion can actually fail: a fixed 500pt-wide element
    /// inside a 320pt proposal must measure as overflowing. (Same "a regression
    /// test that can't fail is worthless" convention as the sibling overflow file.)
    private struct WiderThanScreenStandIn: View {
        var body: some View {
            Text("x").frame(width: 500).padding(.horizontal, Space.s5)
        }
    }

    func testWidthMeasurementWouldCatchAnOverflowingStandIn() {
        let fit = naturalFitSize(AnyView(WiderThanScreenStandIn()), width: 320)
        XCTAssertGreaterThan(fit.width, 321,
                             "sanity check: a 500pt-wide stand-in must measure wider than 320pt, else the "
                             + "no-horizontal-overflow assertions cannot be trusted")
    }

    // MARK: - 3-outcome equal weight (§5, C4)

    private let referenceDate = Date(timeIntervalSince1970: 1_735_689_600)

    private func freshState() -> CravingState {
        CravingState(store: InMemoryCravingStore(), notifications: NoopNotificationScheduler(),
                     clock: { self.referenceDate })
    }

    private func atOutcome() -> CravingState {
        let s = freshState()
        s.startRecommended()
        s.finishRunningRound()
        XCTAssertEqual(s.phase, .outcome)
        return s
    }

    /// "It passed" and "I vaped" are the two terminal outcomes; both must cost
    /// exactly one interaction and reach the same compassionate close — no
    /// structural de-emphasis of the vaped path.
    func testPassedAndVapedAreStructurallySymmetric() {
        let passed = atOutcome(); passed.recordPassed()
        XCTAssertEqual(passed.phase, .closed)
        XCTAssertEqual(passed.interactionCount, 1)
        XCTAssertEqual(passed.closePassed, true)

        let vaped = atOutcome(); vaped.recordVaped()
        XCTAssertEqual(vaped.phase, .closed)
        XCTAssertEqual(vaped.interactionCount, 1)
        XCTAssertEqual(vaped.closePassed, false)

        // Same interaction cost, same terminal phase — the only difference is the
        // data (passed true/false), never the weight.
        XCTAssertEqual(passed.interactionCount, vaped.interactionCount)
        XCTAssertEqual(passed.phase, vaped.phase)
    }

    /// "Still craving" is NOT an outcome (C4): it advances the flow rather than
    /// resolving the episode, so it can never read as a failure verdict.
    func testStillCravingIsNotATerminalOutcome() {
        let s = atOutcome()
        s.stillCraving()
        XCTAssertEqual(s.phase, .escalation, "still craving advances, it does not resolve")
        XCTAssertNil(s.closePassed, "still craving records no passed/failed verdict")
    }

    /// The copy the vaped path shows must be non-punitive: the after-lapse reframe
    /// and the close line are both non-empty and denylist-clean (no shame/blame).
    func testVapedPathCopyIsNonEmptyAndDenylistClean() {
        let s = atOutcome(); s.recordVaped()
        let reframe = try? XCTUnwrap(s.afterLapseLine)
        XCTAssertNotNil(reframe, "the vaped path must offer one AVE-interrupting reframe")
        if let reframe {
            XCTAssertFalse(reframe.isEmpty)
            XCTAssertNil(ProhibitedLanguage.firstMatch(in: reframe), "after-lapse reframe must be denylist-clean")
        }
        let close = s.closeText()
        XCTAssertFalse(close.isEmpty)
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: close), "vaped close copy must be denylist-clean")
    }

    /// The passed close copy is likewise non-empty and denylist-clean — symmetry
    /// of tone, not just of structure.
    func testPassedPathCloseCopyIsNonEmptyAndDenylistClean() {
        let s = atOutcome(); s.recordPassed()
        let close = s.closeText()
        XCTAssertFalse(close.isEmpty)
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: close), "passed close copy must be denylist-clean")
    }

    // MARK: - VoiceOver: every dynamic control label is non-empty (and safe)

    /// Every string the flow feeds a control as its accessibility label (button
    /// titles come straight from these) must be non-empty and denylist-clean, in
    /// every phase where it is shown. (Static literals like "It passed" / "Close"
    /// are non-empty by construction; this pins the DYNAMIC ones.)
    func testDynamicControlLabelsAreNonEmptyAndDenylistClean() {
        // Recommendation (step 0) and escalation (step 1) both word a headline,
        // a reason, and per-option labels via the deterministic copy layer.
        for phase in [CravingState.Phase.recommendation, .escalation] {
            let s = CravingState.preview(phase)
            let strings = [s.recommendationTitle(), s.recommendationReason(),
                           s.escalationHeadline(), s.learningLine()]
                + s.otherOptions.map { s.optionLabel($0) }
            for label in strings {
                XCTAssertFalse(label.trimmingCharacters(in: .whitespaces).isEmpty,
                               "\(phase): a control label was empty")
                XCTAssertNil(ProhibitedLanguage.firstMatch(in: label),
                             "\(phase): control label \"\(label)\" must be denylist-clean")
            }
        }

        // Close screen labels.
        let closed = CravingState.preview(.closed)
        for label in [closed.closeText(), closed.learningLine()] {
            XCTAssertFalse(label.isEmpty)
            XCTAssertNil(ProhibitedLanguage.firstMatch(in: label))
        }
    }

    // MARK: - Reduce Motion: meaning survives without animation

    /// Motion in this flow is decorative and token-driven. The offset a page
    /// entrance travels must be a real, non-zero value the Reduce-Motion branch can
    /// collapse to zero (a zero token would make "with vs without motion"
    /// meaningless).
    func testPageEntranceOffsetIsANonZeroToken() {
        XCTAssertGreaterThan(Motion.pageEntranceOffset, 0)
    }

    /// No information is conveyed by motion alone: every screen renders its full
    /// content — measured with NO animation in flight — to a finite, non-zero size.
    /// The overflow suite proves the same content also fits; here the point is that
    /// the meaning is present statically, independent of any entrance/breathing
    /// animation.
    func testEveryScreenRendersFullyWithoutAnimation() {
        for phase in phases {
            let fit = naturalFitSize(flow(phase), width: 320)
            XCTAssertTrue(fit.width > 0 && fit.height > 0 && fit.width.isFinite && fit.height.isFinite,
                          "\(phase): screen must render its content at a finite, non-zero size with no motion")
        }
    }
}

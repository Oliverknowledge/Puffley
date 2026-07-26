import XCTest
import SwiftUI
import UIKit
@testable import Puffley

/// Structural regression coverage for the craving screens'
/// no-scrolling-at-normal-sizes requirement (`docs/phase-6-api-contract.md`
/// Agent A constraints: "SE-safe (controls reachable without scrolling on
/// 375×667)"). The reworked flow's screens (`RecommendationView`/`RunningView`/
/// `OutcomeView`/`FinalSupportView`/`TalkItThroughView`/`ClosedView`) are each
/// `ZStack { background; FittingScrollView { VStack(spacing:) { Spacer(); ...;
/// Spacer() } } }`. `FittingScrollView` renders its content directly
/// (centered, non-scrolling) at every non-accessibility size — including the
/// largest standard size, `.xxxLarge`, which this suite measures — and only
/// wraps it in a `ScrollView` at accessibility text sizes. So at the sizes
/// measured here the effective layout is exactly the centered, non-scrolling
/// `VStack`, and `sizeThatFits` reports its finite natural height (the scroll
/// fallback is an accessibility-only safety net verified visually, not the
/// shape measured here).
///
/// **Technique used instead:** ask a DETACHED (not window-attached)
/// `UIHostingController` for `sizeThatFits(in:)` at the device's WIDTH with
/// an unconstrained (`.greatestFiniteMagnitude`) height. Verified empirically
/// (see commit history / team-lead conversation) that for this specific
/// shape — a `VStack` whose only flexible children are `Spacer(minLength:)`,
/// with no `ScrollView` anywhere in the tree — this reports the natural
/// MINIMUM height the content needs: every `Spacer` collapses to its
/// `minLength` and every fixed-height/intrinsic child (chips, buttons, the
/// countdown ring, text) reports its own real size. That minimum is exactly
/// "how tall would this screen need to be to lay out without anything being
/// compressed or pushed off-window" — the right question for a screen that
/// is not allowed to scroll. Comparing it against the FULL device height
/// (375×667 / 402×781 — the same literal screen sizes
/// `TodayOverflowRegressionTests`/`ReflectionOverflowRegressionTests` use)
/// answers "does it fit."
///
/// This is deliberately NOT the same technique
/// `OnboardingOverflowVerificationTests` uses for horizontal-only checks,
/// and NOT the "false results" width-only `sizeThatFits` that
/// `OnboardingCTAVisibilityTests`' header warns against for ITS screens —
/// that warning applies to screens that DO contain a `ScrollView`, where an
/// unconstrained proposal lets the `ScrollView` quietly absorb overflow that
/// a real, fixed-size window would show as content pushed below the fold.
/// These three screens have no `ScrollView` to absorb anything, so there is
/// no such hiding place: `sizeThatFits`'s unconstrained answer and a real
/// fixed-window's layout describe the same content for the same reason a
/// `.fixedSize()` `VStack` and a window-constrained one only differ in
/// whether the `Spacer`s get to expand — which does not change whether the
/// NON-flexible content already exceeds the window.
///
/// **Proven to actually catch a regression** below
/// (`testTheMeasurementWouldFailForATallerThanScreenStandIn`), the same
/// "regression test that can't fail is worthless" standard the other
/// Phase 3/4 files hold themselves to.
@MainActor
final class CravingOverflowRegressionTests: XCTestCase {

    private struct DeviceBox {
        let name: String
        let size: CGSize
    }

    private let iPhoneSE = DeviceBox(name: "iPhone SE", size: CGSize(width: 375, height: 667))
    private let iPhone17Pro = DeviceBox(name: "iPhone 17 Pro", size: CGSize(width: 402, height: 781))

    private func naturalFitSize(_ view: AnyView, width: CGFloat) -> CGSize {
        let host = UIHostingController(rootView: view)
        return host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
    }

    private func screens() -> [(name: String, make: () -> AnyView)] {
        [
            ("recommendation", { AnyView(CravingFlowView(state: .preview(.recommendation))) }),
            ("running", { AnyView(CravingFlowView(state: .preview(.running, remaining: 240))) }),
            ("outcome", { AnyView(CravingFlowView(state: .preview(.outcome))) }),
            ("escalation", { AnyView(CravingFlowView(state: .preview(.escalation))) }),
            ("finalSupport", { AnyView(CravingFlowView(state: .preview(.finalSupport))) }),
            ("talkItThrough", { AnyView(CravingFlowView(state: .preview(.talkItThrough))) }),
            ("closed", { AnyView(CravingFlowView(state: .preview(.closed))) }),
        ]
    }

    private func assertFitsWithoutScrolling(
        _ view: AnyView, box: DeviceBox, screenName: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let fit = naturalFitSize(view, width: box.size.width)
        XCTAssertLessThanOrEqual(
            fit.height, box.size.height,
            "\(screenName) on \(box.name) (\(Int(box.size.width))x\(Int(box.size.height))pt): natural content "
            + "height is \(fit.height)pt, \(fit.height - box.size.height)pt taller than the viewport — this "
            + "screen has no ScrollView, so that content either gets clipped or squeezed off-window",
            file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            fit.width, box.size.width + 1,
            "\(screenName) on \(box.name): ideal width (\(fit.width)pt) exceeds the \(box.size.width)pt viewport — horizontal overflow",
            file: file, line: line
        )
    }

    // MARK: Fits without scrolling — every phase, both devices

    func testEveryCravingScreenFitsWithoutScrollingOnSE() {
        for s in screens() {
            assertFitsWithoutScrolling(s.make(), box: iPhoneSE, screenName: s.name)
        }
    }

    func testEveryCravingScreenFitsWithoutScrollingOniPhone17Pro() {
        for s in screens() {
            assertFitsWithoutScrolling(s.make(), box: iPhone17Pro, screenName: s.name)
        }
    }

    // MARK: Dynamic Type XXL, smallest device — the worst case

    /// `Typo` now scales for real: every style is a text-style-anchored system
    /// font (`Font.system(_:design:weight:)`) and the hero numeral is the
    /// `heroNumeralFont()` `@ScaledMetric` modifier (`DesignSystem/Typography.swift`).
    /// So this test genuinely exercises font growth, not just layout structure —
    /// the same string measures materially taller at `.xxxLarge` than at the
    /// default (confirmed by `TypographyScalingTests`). At the largest *standard*
    /// size the craving screens must still fit SE without scrolling; the
    /// separate accessibility-size behaviour (where stacked layouts may reflow)
    /// is covered by `CravingDynamicTypeAccessibilityTests`.
    func testEveryCravingScreenFitsWithoutScrollingOnSEAtXXLDynamicType() {
        for s in screens() {
            let wrapped = AnyView(s.make().environment(\.dynamicTypeSize, .xxxLarge))
            assertFitsWithoutScrolling(wrapped, box: iPhoneSE, screenName: "\(s.name) @ .xxxLarge")
        }
    }

    // MARK: The clinician-endorsed recommendation — the tallest this screen gets

    /// The recommendation screen carrying a Continuity Plan's endorsement
    /// (`ContinuityEndorsementNote`: an attribution line plus the clinician's
    /// verbatim quote) is strictly taller than the standalone one, and it is the
    /// variant a demo actually shows. It has to clear the same bar.
    ///
    /// This is the case the suite could not previously see: `screens()` builds every
    /// state with no plan, so the endorsement never appeared in a measurement. It was
    /// added after a simulator check showed the note pushing "Start" below the fold at
    /// an ACCESSIBILITY size — allowed there (`FittingScrollView` scrolls, and
    /// `ui-spec.md` §2 permits reflow above XXL), but never allowed at `.xxxLarge`,
    /// where there is no scroll view to absorb it.
    private func endorsedRecommendation() -> AnyView {
        let plan = try! ContinuityPlanDecoder.decode(ContinuityPlanFixture.json())
        return AnyView(CravingFlowView(state: .preview(.recommendation, continuityPlan: plan)))
    }

    func testTheEndorsedRecommendationFitsWithoutScrollingOnSE() {
        assertFitsWithoutScrolling(endorsedRecommendation(), box: iPhoneSE,
                                   screenName: "recommendation + clinician endorsement")
    }

    func testTheEndorsedRecommendationFitsWithoutScrollingOnSEAtXXLDynamicType() {
        let wrapped = AnyView(endorsedRecommendation().environment(\.dynamicTypeSize, .xxxLarge))
        assertFitsWithoutScrolling(wrapped, box: iPhoneSE,
                                   screenName: "recommendation + clinician endorsement @ .xxxLarge")
    }

    /// The endorsement must actually cost height — otherwise the two tests above
    /// would pass whether or not the note rendered at all, and this suite would be
    /// measuring the standalone screen twice.
    func testTheEndorsementIsWhatMakesTheScreenTaller() {
        let plain = naturalFitSize(AnyView(CravingFlowView(state: .preview(.recommendation))),
                                   width: iPhoneSE.size.width)
        let endorsed = naturalFitSize(endorsedRecommendation(), width: iPhoneSE.size.width)
        XCTAssertGreaterThan(
            endorsed.height, plain.height,
            "the endorsed recommendation measured no taller than the standalone one (\(endorsed.height)pt vs "
            + "\(plain.height)pt) — the endorsement note is not rendering, so the two fit assertions above "
            + "are measuring the wrong screen"
        )
    }

    // MARK: Proof this assertion actually catches the regression it targets

    /// A stand-in shaped like the real defect this test guards against: a
    /// `VStack` with no `ScrollView`, non-flexible content alone taller than
    /// any device height in this suite. Not a production code change —
    /// exists only in this test file, the same convention
    /// `TodayOverflowRegressionTests`'/`ReflectionOverflowRegressionTests`'
    /// `Buried...Layout` stand-ins use for defects with no real pre-fix
    /// commit to check out against.
    private struct TallerThanScreenStandIn: View {
        var body: some View {
            VStack(spacing: Space.s7) {
                ForEach(0..<10, id: \.self) { _ in
                    Text("Did the craving pass?").font(Typo.title1)
                }
                PrimaryButton("It passed") {}
                SecondaryButton("I vaped") {}
            }
            .padding(.horizontal, Space.s5)
        }
    }

    func testTheMeasurementWouldFailForATallerThanScreenStandIn() {
        let fit = naturalFitSize(AnyView(TallerThanScreenStandIn()), width: iPhoneSE.size.width)
        XCTAssertGreaterThan(
            fit.height, iPhoneSE.size.height,
            "sanity check failed: the taller-than-screen stand-in should measure as broken (natural height > "
            + "\(iPhoneSE.size.height)pt); if it doesn't, testEveryCravingScreenFitsWithoutScrolling... above "
            + "cannot be trusted to catch a real regression"
        )
    }
}

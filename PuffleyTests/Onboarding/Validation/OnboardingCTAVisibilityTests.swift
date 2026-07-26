import XCTest
import SwiftUI
import UIKit
@testable import Puffley

/// CTA-visibility regression coverage.
///
/// History: an early overflow test only ever checked WIDTH, so it missed a
/// real defect — a step's "Continue" rendered ~95% below the fold on iPhone
/// SE. The first fix moved the CTA to a sibling below the scroll view; the
/// redesign (`docs/ui-spec-v2.md` §5) formalises this: every step's
/// `OnboardingScaffold` pins the caller's `BottomCTABar` via
/// `.safeAreaInset(edge: .bottom) { cta() }`, so content scrolls *under* the
/// bar and the bar hugs the home indicator (and rises above the keyboard on
/// the baseline-entry step).
///
/// **What this asserts — the actual requirement:** the pinned CTA reserves a
/// real, non-collapsed slot within the visible window that content cannot
/// cover.
///
/// **How it's measured, stated plainly:** SwiftUI does not materialise
/// `PrimaryButton` (or the mascot, headings, option cards) as individually
/// findable `UIView`s — everything is drawn onto the hosting view's layer.
/// What IS reliably readable is the scaffold's backing `UIScrollView`. Because
/// the CTA is attached with `.safeAreaInset(edge: .bottom)`, SwiftUI extends
/// that scroll view's bottom content inset by exactly the bar's laid-out
/// height so scrolled content clears it. `adjustedContentInset.bottom` (which
/// folds in that safe-area contribution) is therefore a faithful, non-hardcoded
/// proxy for "the CTA occupies a real reserved slot at the bottom of the
/// viewport." Asserting it is at least the 44pt minimum tap target
/// (`docs/ui-spec-v2.md` §5 / `docs/ui-spec.md` §3) proves the slot is a real
/// tappable area, not a collapsed sliver — without guessing the bar's exact
/// pixel height and without reinstating any "never scrolls" invariant (content
/// above the bar is free to scroll, as it now correctly does).
@MainActor
final class OnboardingCTAVisibilityTests: XCTestCase {

    private struct DeviceBox {
        let name: String
        let size: CGSize
    }

    private let iPhoneSE = DeviceBox(name: "iPhone SE", size: CGSize(width: 375, height: 647))
    private let iPhone17Pro = DeviceBox(name: "iPhone 17 Pro", size: CGSize(width: 402, height: 781))

    /// `docs/ui-spec-v2.md` §5 / `docs/ui-spec.md` §3: "minimum tap target
    /// 44×44" — the floor for what counts as a real, usable CTA slot rather
    /// than a sliver.
    private let minimumTapTarget: CGFloat = 44

    private struct ScreenCase {
        let name: String
        let make: () -> AnyView
    }

    private var estimateHelperExpandedState: OnboardingState {
        let state = OnboardingState.preview(step: .baseline, baseline: "")
        state.isEstimateHelperExpanded = true
        return state
    }

    /// Every step that renders a `BottomCTABar` through `OnboardingScaffold`.
    private func allScreens() -> [ScreenCase] {
        [
            ScreenCase(name: "Arrive") { AnyView(ArriveStepView(state: .preview(step: .arrive))) },
            ScreenCase(name: "Intent") { AnyView(IntentStepView(state: .preview(step: .intent))) },
            ScreenCase(name: "Intent (selected)") { AnyView(IntentStepView(state: .preview(step: .intent, intent: .cutDown))) },
            ScreenCase(name: "Baseline (valid)") { AnyView(BaselineStepView(state: .preview(step: .baseline, baseline: "60"))) },
            ScreenCase(name: "Baseline (above-maximum inline error)") { AnyView(BaselineStepView(state: .preview(step: .baseline, baseline: "9000"))) },
            ScreenCase(name: "Baseline (estimate helper expanded)") { AnyView(BaselineStepView(state: self.estimateHelperExpandedState)) },
            ScreenCase(name: "Horizon") { AnyView(HorizonStepView(state: .preview(step: .horizon, baseline: "5"))) },
            ScreenCase(name: "Relief") { AnyView(ReliefStepView(state: .preview(step: .relief, baseline: "5"))) },
            ScreenCase(name: "Plan") { AnyView(PlanStepView(state: .preview(step: .plan, baseline: "60"))) },
            ScreenCase(name: "First pause") { AnyView(FirstPauseStepView(state: .preview(step: .firstPause, baseline: "5"))) },
        ]
    }

    // MARK: Real, laid-out hierarchy

    private func layOut(_ view: AnyView, size: CGSize) -> (host: UIHostingController<AnyView>, window: UIWindow) {
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.isHidden = false
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        // A second pass: SwiftUI's first layout pass inside a fresh window
        // can under-report geometry before it settles.
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        return (host, window)
    }

    private func findScrollView(in view: UIView) -> UIScrollView? {
        if let scrollView = view as? UIScrollView {
            return scrollView
        }
        for subview in view.subviews {
            if let found = findScrollView(in: subview) {
                return found
            }
        }
        return nil
    }

    /// The reserved CTA slot: the scroll view's bottom inset contributed by the
    /// `.safeAreaInset(edge: .bottom)` bar. Prefers `adjustedContentInset`
    /// (which folds the safe-area contribution in) and falls back to the raw
    /// `contentInset`/`safeAreaInsets` bottom, taking the largest signal.
    private func ctaSlotHeight(_ scrollView: UIScrollView) -> CGFloat {
        max(scrollView.adjustedContentInset.bottom,
            scrollView.contentInset.bottom,
            scrollView.safeAreaInsets.bottom)
    }

    private func assertCTAHasAVisibleSlot(
        _ view: AnyView, box: DeviceBox, screenName: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let (host, window) = layOut(view, size: box.size)
        _ = window // keep the window alive for the duration of the assertion
        guard let scrollView = findScrollView(in: host.view) else {
            XCTFail("\(screenName): could not locate the OnboardingScaffold ScrollView in the hosted hierarchy", file: file, line: line)
            return
        }
        let slot = ctaSlotHeight(scrollView)
        XCTAssertGreaterThanOrEqual(
            slot, minimumTapTarget,
            "\(screenName) on \(box.name) (\(Int(box.size.width))x\(Int(box.size.height))pt): the pinned BottomCTABar reserves only \(slot)pt of bottom inset (adjusted=\(scrollView.adjustedContentInset.bottom), content=\(scrollView.contentInset.bottom), safeArea=\(scrollView.safeAreaInsets.bottom)) — that is below the 44pt minimum tap target, so the CTA has no real reachable slot",
            file: file, line: line
        )
    }

    // MARK: CTA visible — every screen, both devices

    func testEveryOnboardingScreenCTAHasAVisibleSlotOnSE() {
        for c in allScreens() {
            assertCTAHasAVisibleSlot(c.make(), box: iPhoneSE, screenName: c.name)
        }
    }

    func testEveryOnboardingScreenCTAHasAVisibleSlotOniPhone17Pro() {
        for c in allScreens() {
            assertCTAHasAVisibleSlot(c.make(), box: iPhone17Pro, screenName: c.name)
        }
    }

    // MARK: Current use with the estimate helper expanded — the tallest state

    func testCurrentUseWithEstimateHelperExpandedCTAHasAVisibleSlotOnSE() {
        assertCTAHasAVisibleSlot(
            AnyView(BaselineStepView(state: estimateHelperExpandedState)),
            box: iPhoneSE,
            screenName: "Current use (estimate helper expanded) CTA reachability"
        )
    }

    func testCurrentUseWithEstimateHelperExpandedCTAHasAVisibleSlotOniPhone17Pro() {
        assertCTAHasAVisibleSlot(
            AnyView(BaselineStepView(state: estimateHelperExpandedState)),
            box: iPhone17Pro,
            screenName: "Current use (estimate helper expanded) CTA reachability"
        )
    }

    // MARK: Dynamic Type — smallest device, largest type: the worst case

    func testEveryOnboardingScreenCTAHasAVisibleSlotOnSEAtAccessibilityXXL() {
        for c in allScreens() {
            let wrapped = AnyView(c.make().environment(\.dynamicTypeSize, .accessibility3))
            assertCTAHasAVisibleSlot(wrapped, box: iPhoneSE, screenName: "\(c.name) @ .accessibility3")
        }
    }
}

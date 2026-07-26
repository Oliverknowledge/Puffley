import XCTest
import SwiftUI
import UIKit
@testable import Puffley

/// Structural regression coverage for `ReflectionView`'s pinned "Confirm" CTA
/// (`docs/phase-4-api-contract.md`, Agent A: "SE-safe pinned CTA (reuse the
/// OnboardingScaffold/Today pattern — controls visible without scrolling on
/// 375×667)"). `ReflectionView` already implements the fix prophylactically
/// — the scrollable review content and `bottomControls` (Confirm) are
/// siblings in an outer `VStack(spacing: 0)`, with Confirm outside the
/// `ScrollView` (see that file's header comment). This is the regression
/// test that keeps it that way.
///
/// Technique is `TodayOverflowRegressionTests`'/`OnboardingCTAVisibilityTests`'
/// verbatim: host the view in a real, laid-out `UIWindow`, locate the
/// `ScrollView`'s backing `UIScrollView`, and measure the real slot below it
/// in WINDOW coordinates via `convert(_:to:nil)`. Offscreen
/// `drawHierarchy`/width-only `sizeThatFits` gave false results in earlier
/// phases and are deliberately not used here.
///
/// **Floor used:** 56pt — `PrimaryButton.swift` fixes `PuffleyButtonStyle(height: 56, ...)`
/// for every `PrimaryButton`, including `ReflectionView`'s "Confirm". A slot
/// below the `ScrollView` narrower than that means Confirm is already being
/// clipped or squeezed, not just tight — a real invariant pulled from the
/// button's own implementation, matching `TodayOverflowRegressionTests`'
/// 72pt-from-`LogButton` convention rather than a guessed constant.
///
/// **The offer state is the interesting case.** It inserts `ReanchorOfferCard`
/// — an entire extra `BaseCard` with two buttons and body copy — ABOVE the
/// pinned CTA, inside the scrollable region. If that card were ever moved
/// outside the `ScrollView`, or the `ScrollView`/pinned-CTA split were ever
/// removed, the offer state is the one most likely to actually push Confirm
/// off-screen on SE — so it gets equal billing with the normal state below,
/// not a token mention.
///
/// **Limitation, same as the Today/Onboarding files':** SwiftUI does not
/// materialize `PrimaryButton`/`ReanchorOfferCard`/`StatTile` etc. as
/// individually findable `UIView`s. What's asserted is the SLOT allocated to
/// the pinned `bottomControls` `VStack` — `window.height - scrollView.frame.maxY`
/// — a faithful proxy for "Confirm is on-screen with real room" under
/// `ReflectionView`'s current `VStack(spacing: 0) { ScrollView { ... };
/// if !alreadyReflectedToday { bottomControls } }` structure, not a
/// measurement of the button's own pixels.
@MainActor
final class ReflectionOverflowRegressionTests: XCTestCase {

    private struct DeviceBox {
        let name: String
        let size: CGSize
    }

    private let iPhoneSE = DeviceBox(name: "iPhone SE", size: CGSize(width: 375, height: 667))
    private let iPhone17Pro = DeviceBox(name: "iPhone 17 Pro", size: CGSize(width: 402, height: 781))

    /// `PrimaryButton.swift`: `PuffleyButtonStyle(height: 56, ...)`.
    private let confirmButtonHeight: CGFloat = 56

    // MARK: Real, laid-out hierarchy (same technique as the Today/Onboarding files)

    private func layOut(_ view: AnyView, size: CGSize) -> (host: UIHostingController<AnyView>, window: UIWindow) {
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.isHidden = false
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        // Second pass: SwiftUI's first layout pass in a fresh window can
        // under-report geometry before it settles.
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

    private func confirmSlotHeight(_ view: AnyView, box: DeviceBox) -> CGFloat? {
        let (host, window) = layOut(view, size: box.size)
        _ = window // keep the window alive for the duration of the measurement
        guard let scrollView = findScrollView(in: host.view) else { return nil }
        let frameInWindow = scrollView.convert(scrollView.bounds, to: nil)
        return box.size.height - frameInWindow.maxY
    }

    private func assertConfirmHasAVisibleSlot(
        _ view: AnyView, box: DeviceBox, screenName: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        guard let slotHeight = confirmSlotHeight(view, box: box) else {
            XCTFail("\(screenName): could not locate ReflectionView's ScrollView in the hosted hierarchy", file: file, line: line)
            return
        }
        XCTAssertGreaterThanOrEqual(
            slotHeight, confirmButtonHeight,
            "\(screenName) on \(box.name) (\(Int(box.size.width))x\(Int(box.size.height))pt): only \(slotHeight)pt "
            + "remains below the ScrollView — Confirm (56pt) does not have a real, non-collapsed slot and is not "
            + "reachable without scrolling",
            file: file, line: line
        )
    }

    // MARK: Confirm reachable without scrolling — normal + offer states, both devices

    /// `alreadyReflected` is deliberately excluded here — that state renders
    /// no Confirm at all (`ReflectionView`: `if !state.alreadyReflectedToday
    /// { bottomControls }`), so "is Confirm reachable" doesn't apply to it.
    /// It gets its own, different assertion below.
    private func statesWithConfirm() -> [(name: String, state: () -> ReflectionState)] {
        [
            ("normal", { .preview() }),
            ("offer", { .preview(offer: true) }),
        ]
    }

    func testConfirmHasAVisibleSlotOnSEAcrossNormalAndOfferStates() {
        for c in statesWithConfirm() {
            assertConfirmHasAVisibleSlot(
                AnyView(ReflectionView(state: c.state())), box: iPhoneSE, screenName: "Reflection (\(c.name))"
            )
        }
    }

    func testConfirmHasAVisibleSlotOniPhone17ProAcrossNormalAndOfferStates() {
        for c in statesWithConfirm() {
            assertConfirmHasAVisibleSlot(
                AnyView(ReflectionView(state: c.state())), box: iPhone17Pro, screenName: "Reflection (\(c.name))"
            )
        }
    }

    // MARK: Dynamic Type XXL, smallest device — the worst case, all three states

    func testConfirmHasAVisibleSlotOnSEAtXXLDynamicType() {
        for c in statesWithConfirm() {
            let wrapped = AnyView(ReflectionView(state: c.state()).environment(\.dynamicTypeSize, .xxxLarge))
            assertConfirmHasAVisibleSlot(wrapped, box: iPhoneSE, screenName: "Reflection (\(c.name)) @ .xxxLarge")
        }
    }

    /// The already-reflected state has no Confirm, but it must still fit
    /// vertically at SE + XXL Dynamic Type without the `AlreadyReflectedCard`
    /// itself needing to scroll past the fold in a way that leaves a
    /// half-cut card. Proxy: the ScrollView must be locatable and must not
    /// be reporting a degenerate near-zero frame (which would indicate the
    /// content collapsed rather than laid out).
    func testAlreadyReflectedStateLaysOutWithANonDegenerateScrollRegionOnSEAtXXLDynamicType() {
        let wrapped = AnyView(ReflectionView(state: .preview(alreadyReflected: true)).environment(\.dynamicTypeSize, .xxxLarge))
        let (host, window) = layOut(wrapped, size: iPhoneSE.size)
        _ = window
        guard let scrollView = findScrollView(in: host.view) else {
            XCTFail("could not locate ReflectionView's ScrollView for the already-reflected state")
            return
        }
        let frameInWindow = scrollView.convert(scrollView.bounds, to: nil)
        XCTAssertGreaterThan(frameInWindow.height, 100,
                             "the already-reflected state's ScrollView collapsed to a near-zero frame at XXL Dynamic Type on SE")
    }

    // MARK: Proof this assertion actually catches the regression it targets

    /// `ReflectionView` has no known pre-fix commit to check out (it shipped
    /// with the pinning already in place, unlike Phase 2's `PrivacyStepView`).
    /// To satisfy "a regression test that can't fail is worthless," this
    /// reconstructs the SAME class of defect locally — the offer card AND
    /// Confirm both living INSIDE the `ScrollView` with nothing pinned below
    /// it — and asserts the measurement technique correctly reports it as
    /// broken (a near-zero slot). Not a production code change;
    /// `BuriedConfirmLayout` exists only in this test file, standing in for
    /// "what ReflectionView would look like if the pinning regressed."
    private struct BuriedConfirmLayout: View {
        var body: some View {
            ScrollView {
                VStack(spacing: Space.s6) {
                    SpeechBubble("How did today go?")
                    PuffleyMascot(.settled, size: 72)
                    ReflectionStatsRow(actual: 8, target: 12, containsEstimates: false)
                    ReanchorOfferCard(onAccept: {}, onDecline: {})
                    TomorrowTargetControl(value: .constant(12), suggested: 12)
                    PrimaryButton("Confirm") {}
                }
                .padding(.horizontal, Space.s5)
                .padding(.vertical, Space.s6)
            }
        }
    }

    func testTheMeasurementWouldFailIfConfirmWereBuriedInTheScrollRegion() {
        let buried = AnyView(BuriedConfirmLayout())
        guard let slotHeight = confirmSlotHeight(buried, box: iPhoneSE) else {
            XCTFail("expected to locate a ScrollView in the buried-Confirm stand-in")
            return
        }
        // By construction: the ScrollView is the ONLY child, so its frame
        // fills the window and the slot below it is ~0pt.
        XCTAssertLessThan(
            slotHeight, confirmButtonHeight,
            "sanity check failed: the buried-Confirm stand-in should measure as broken (slot < 56pt); "
            + "if it doesn't, testConfirmHasAVisibleSlot... above cannot be trusted to catch a real regression"
        )
    }
}

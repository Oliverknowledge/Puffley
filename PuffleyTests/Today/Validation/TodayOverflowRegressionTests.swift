import XCTest
import SwiftUI
import UIKit
@testable import Puffley

/// Structural regression coverage for the Today screen's most important
/// requirement (`docs/phase-3-api-contract.md` §A3): "The bottom controls
/// must stay visible without scrolling on iPhone SE." `TodayView` already
/// implements the fix prophylactically — `+1`/`+5`, the undo pill, and "Add
/// earlier today" sit in a `VStack` pinned as a sibling BELOW the
/// `ScrollView`, never inside it (see that file's header comment). This
/// file is the regression test that keeps it that way.
///
/// Technique is `OnboardingCTAVisibilityTests`' (Phase 2), reused verbatim
/// rather than reinvented: host the view in a real, laid-out `UIWindow`,
/// locate the `ScrollView`'s backing `UIScrollView`, and measure the real
/// slot below it in WINDOW coordinates via `convert(_:to:nil)`. Offscreen
/// `drawHierarchy`/width-only `sizeThatFits` gave false results in earlier
/// phases (that file's header explains why) and are deliberately not used
/// here.
///
/// **Floor used:** 72pt, not the 44pt minimum-tap-target `OnboardingCTAVisibilityTests`
/// used for a single CTA. `LogButton.swift` fixes both `+1` and `+5` at a
/// literal 72pt height (`PuffleyButtonStyle(height: 72, ...)` in both
/// `.increment` and `.batch` cases) — the buttons themselves cannot render
/// correctly in less than 72pt, so a slot below the `ScrollView` narrower
/// than that means the log buttons are already being clipped or squeezed,
/// not just "tight." This is a real invariant pulled from the button's own
/// implementation, not a guessed constant.
///
/// **Limitation, same as Phase 2's:** SwiftUI does not materialize
/// `LogButton`/`TertiaryButton`/`TodayUndoPill` as individually findable
/// `UIView`s, so this cannot assert on the buttons' own frames directly.
/// What's asserted is the SLOT allocated to the pinned `bottomControls`
/// `VStack` — `window.height - scrollView.frame.maxY` — which is a faithful
/// proxy for "the log-button row is on-screen with real room" under
/// `TodayView`'s current `VStack(spacing: 0) { ScrollView { ... };
/// bottomControls }` structure (bottomControls is non-flexible, so it
/// always gets its full natural height and the ScrollView absorbs
/// whatever's left) — not a measurement of the buttons' individual pixels.
@MainActor
final class TodayOverflowRegressionTests: XCTestCase {

    private struct DeviceBox {
        let name: String
        let size: CGSize
    }

    // Matches TodayView's own `#Preview("Today — iPhone SE (375×667) ...")`.
    private let iPhoneSE = DeviceBox(name: "iPhone SE", size: CGSize(width: 375, height: 667))
    // Matches OnboardingCTAVisibilityTests' 17 Pro content box, for
    // consistency with the rest of the suite's device conventions.
    private let iPhone17Pro = DeviceBox(name: "iPhone 17 Pro", size: CGSize(width: 402, height: 781))

    /// `LogButton.swift`: both kinds fix `height: 72` in `PuffleyButtonStyle`.
    private let logButtonHeight: CGFloat = 72

    // MARK: Real, laid-out hierarchy (same technique as OnboardingCTAVisibilityTests)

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

    /// The slot allocated below the `ScrollView`, in window coordinates —
    /// where `TodayView`'s pinned `bottomControls` (undo pill, `+1`/`+5`,
    /// "Add earlier today") actually renders.
    private func logButtonRowSlotHeight(_ view: AnyView, box: DeviceBox) -> CGFloat? {
        let (host, window) = layOut(view, size: box.size)
        _ = window // keep the window alive for the duration of the measurement
        guard let scrollView = findScrollView(in: host.view) else { return nil }
        let frameInWindow = scrollView.convert(scrollView.bounds, to: nil)
        return box.size.height - frameInWindow.maxY
    }

    private func assertLogButtonRowHasAVisibleSlot(
        _ view: AnyView, box: DeviceBox, screenName: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        guard let slotHeight = logButtonRowSlotHeight(view, box: box) else {
            XCTFail("\(screenName): could not locate TodayView's ScrollView in the hosted hierarchy", file: file, line: line)
            return
        }
        XCTAssertGreaterThanOrEqual(
            slotHeight, logButtonHeight,
            "\(screenName) on \(box.name) (\(Int(box.size.width))x\(Int(box.size.height))pt): only \(slotHeight)pt "
            + "remains below the ScrollView — the +1/+5 log buttons (72pt each) do not have a real, "
            + "non-collapsed slot and are not reachable without scrolling",
            file: file, line: line
        )
    }

    // MARK: Log buttons reachable without scrolling — every state, both devices

    private func statesToCheck() -> [(name: String, state: () -> TodayState)] {
        [
            ("empty", { .preview(status: .empty) }),
            ("normal", { .preview(status: .normal) }),
            ("normal, with undo pill", { .preview(status: .normal, canUndo: true) }),
            ("nearLimit", { .preview(status: .nearLimit) }),
            ("atLimit", { .preview(status: .atLimit) }),
            ("overLimit", { .preview(status: .overLimit) }),
        ]
    }

    func testLogButtonsHaveAVisibleSlotOnSEAcrossAllStates() {
        for c in statesToCheck() {
            assertLogButtonRowHasAVisibleSlot(
                AnyView(TodayView(state: c.state())), box: iPhoneSE, screenName: "Today (\(c.name))"
            )
        }
    }

    func testLogButtonsHaveAVisibleSlotOniPhone17ProAcrossAllStates() {
        for c in statesToCheck() {
            assertLogButtonRowHasAVisibleSlot(
                AnyView(TodayView(state: c.state())), box: iPhone17Pro, screenName: "Today (\(c.name))"
            )
        }
    }

    // MARK: Dynamic Type XXL, smallest device — the worst case

    func testLogButtonsHaveAVisibleSlotOnSEAtXXLDynamicType() {
        for c in statesToCheck() {
            let wrapped = AnyView(TodayView(state: c.state()).environment(\.dynamicTypeSize, .xxxLarge))
            assertLogButtonRowHasAVisibleSlot(wrapped, box: iPhoneSE, screenName: "Today (\(c.name)) @ .xxxLarge")
        }
    }

    // MARK: Proof this assertion actually catches the regression it targets

    /// `TodayView` has no known pre-fix commit to check out (unlike Phase
    /// 2's `PrivacyStepView`, which really did regress once). To satisfy
    /// "a regression test that can't fail is worthless," this reconstructs
    /// the SAME class of defect locally — the log-button row living INSIDE
    /// the `ScrollView` with nothing pinned below it, which is exactly the
    /// shape `TodayView`'s header comment identifies as the bug this
    /// pinning avoids — and asserts the measurement technique correctly
    /// reports it as broken (a near-zero slot). This is not a production
    /// code change; `BuriedLogButtonsLayout` below exists only in this test
    /// file, as a stand-in for "what TodayView would look like if the
    /// pinning regressed."
    private struct BuriedLogButtonsLayout: View {
        let state: TodayState

        var body: some View {
            // Deliberately the pre-fix shape: everything, including the log
            // buttons, inside a single ScrollView with no sibling after it.
            ScrollView {
                VStack(spacing: Space.s6) {
                    Text("Today").font(Typo.subhead).foregroundStyle(Palette.inkSecondary)
                    Text("\(state.snapshot.count) of \(state.snapshot.target) today")
                    HStack(spacing: Space.s4) {
                        LogButton(kind: .increment, title: "+1") {}
                        LogButton(kind: .batch, title: "+5") {}
                    }
                    TertiaryButton("Add earlier today") {}
                }
                .padding(.horizontal, Space.s5)
                .padding(.vertical, Space.s6)
            }
        }
    }

    func testTheMeasurementWouldFailIfLogButtonsWereBuriedInTheScrollRegion() {
        let buried = AnyView(BuriedLogButtonsLayout(state: .preview(status: .normal)))
        guard let slotHeight = logButtonRowSlotHeight(buried, box: iPhoneSE) else {
            XCTFail("expected to locate a ScrollView in the buried-buttons stand-in")
            return
        }
        // By construction: the ScrollView is the ONLY child, so its frame
        // fills the window and the slot below it is ~0pt — the same
        // "0pt by construction" fact OnboardingCTAVisibilityTests verified
        // against the real pre-fix PrivacyStepView.
        XCTAssertLessThan(
            slotHeight, logButtonHeight,
            "sanity check failed: the buried-buttons stand-in should measure as broken (slot < 72pt); "
            + "if it doesn't, testLogButtonsHaveAVisibleSlot... above cannot be trusted to catch a real regression"
        )
    }
}

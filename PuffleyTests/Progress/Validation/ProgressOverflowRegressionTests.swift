import XCTest
import SwiftUI
import UIKit
@testable import Puffley

/// Structural regression coverage for `ProgressView`'s no-horizontal-
/// clipping requirement (`docs/phase-5-api-contract.md` "Agent A —
/// Constraints": "SE-safe (no clipping at 320–440pt; the chart scrolls or
/// fits, the page body never scrolls horizontally)").
///
/// **This is a different question from `TodayOverflowRegressionTests`/
/// `ReflectionOverflowRegressionTests`.** Those files check "is a pinned
/// bottom control still reachable without scrolling" — Progress has no
/// pinned control (`ProgressView`'s own header comment: "unlike
/// Today/Reflection there is no pinned bottom CTA on Progress ... the whole
/// screen is one `ScrollView`"). The regression this file guards is the one
/// `GalleryOverflowVerificationTests` documents actually happening in Phase
/// 1: an oversized, fixed-width child inside a `VStack` inside a
/// vertical-only `ScrollView` widens the stack and gets silently CLIPPED at
/// the screen edge rather than scrolled — vertical scrolling does nothing
/// to rescue horizontal overflow.
///
/// Technique: host the view in a real, laid-out `UIWindow` (the
/// `TodayOverflowRegressionTests` convention — NOT offscreen
/// `drawHierarchy`, NOT `sizeThatFits`-width-only). `sizeThatFits`-width-only
/// is what `GalleryOverflowVerificationTests` used for the very defect this
/// file is modelled on; it isn't reused here because it asks the root view
/// for its *ideal* width rather than measuring what's actually laid out, and
/// because a vertical-only `UIScrollView`'s own `contentSize` does not
/// reliably grow horizontally to report an oversized child in the first
/// place (that's exactly how the Gallery defect stayed invisible on a
/// content-size check). Instead this walks every laid-out, visible subview
/// and takes its frame in WINDOW coordinates via `convert(_:to:nil)` — a
/// subview's `frame`/`bounds` reflect its true laid-out size and position
/// regardless of an ancestor's `clipsToBounds`, so a horizontally
/// overflowing card is caught even though it renders invisibly clipped.
@MainActor
final class ProgressOverflowRegressionTests: XCTestCase {

    private struct DeviceBox {
        let name: String
        let size: CGSize
    }

    private let iPhoneSE = DeviceBox(name: "iPhone SE", size: CGSize(width: 375, height: 667))
    private let iPhone17Pro = DeviceBox(name: "iPhone 17 Pro", size: CGSize(width: 402, height: 781))

    // MARK: Real, laid-out hierarchy (same technique as Today/Reflection)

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

    /// The widest horizontal extent, in WINDOW coordinates, of any laid-out,
    /// visible subview in the hierarchy. Zero-size/hidden/transparent views
    /// are skipped — they carry no rendered pixels to overflow with.
    private func horizontalExtent(of root: UIView) -> (minX: CGFloat, maxX: CGFloat) {
        var minX = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        func visit(_ view: UIView) {
            if view.bounds.width > 0, view.bounds.height > 0, !view.isHidden, view.alpha > 0 {
                let frame = view.convert(view.bounds, to: nil)
                minX = min(minX, frame.minX)
                maxX = max(maxX, frame.maxX)
            }
            for subview in view.subviews { visit(subview) }
        }
        visit(root)
        return (minX, maxX)
    }

    private func assertNoHorizontalOverflow(
        _ view: AnyView, box: DeviceBox, screenName: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let (host, window) = layOut(view, size: box.size)
        _ = window // keep the window alive for the duration of the measurement
        guard let scrollView = findScrollView(in: host.view) else {
            XCTFail("\(screenName): could not locate ProgressView's ScrollView in the hosted hierarchy", file: file, line: line)
            return
        }
        // The page must actually contain rendered content — a near-zero
        // content height would mean the chart/cards silently failed to lay
        // out, not that they "fit".
        XCTAssertGreaterThan(
            scrollView.contentSize.height, 100,
            "\(screenName) on \(box.name): ScrollView content collapsed to \(scrollView.contentSize.height)pt tall — "
            + "the chart card and cards did not lay out",
            file: file, line: line
        )

        let extent = horizontalExtent(of: host.view)
        XCTAssertGreaterThanOrEqual(
            extent.minX, -0.5,
            "\(screenName) on \(box.name) (\(Int(box.size.width))pt wide): a subview's left edge is at "
            + "\(extent.minX)pt, off the left of the window",
            file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            extent.maxX, box.size.width + 0.5,
            "\(screenName) on \(box.name) (\(Int(box.size.width))pt wide): a subview's right edge is at "
            + "\(extent.maxX)pt, past the \(box.size.width)pt window — horizontal overflow/clipping",
            file: file, line: line
        )
    }

    // MARK: Data-rich scenarios (chart card + all three text cards populated), both devices

    private func dataRichScenarios() -> [(name: String, scenario: ProgressScenario)] {
        [("normal", .normal), ("largeCounts", .largeCounts)]
    }

    func testDataRichScenariosFitWithoutHorizontalOverflowOnSE() {
        for s in dataRichScenarios() {
            assertNoHorizontalOverflow(
                AnyView(ProgressView(state: .preview(s.scenario))), box: iPhoneSE, screenName: "Progress (\(s.name))"
            )
        }
    }

    func testDataRichScenariosFitWithoutHorizontalOverflowOniPhone17Pro() {
        for s in dataRichScenarios() {
            assertNoHorizontalOverflow(
                AnyView(ProgressView(state: .preview(s.scenario))), box: iPhone17Pro, screenName: "Progress (\(s.name))"
            )
        }
    }

    // MARK: Every scenario on SE — cheap extra breadth, since the empty/edge
    // states render an entirely different card (ProgressEmptyStateCard vs
    // ProgressChartCard) that the two data-rich scenarios above never exercise.

    func testEveryScenarioFitsWithoutHorizontalOverflowOnSE() {
        let all: [ProgressScenario] = [.empty, .sparse, .normal, .improving, .flat, .worsening, .previousWeekZero, .largeCounts]
        for scenario in all {
            assertNoHorizontalOverflow(
                AnyView(ProgressView(state: .preview(scenario))), box: iPhoneSE, screenName: "Progress (\(scenario))"
            )
        }
    }

    // MARK: Dynamic Type XXL, smallest device, data-rich scenarios

    func testDataRichScenariosFitWithoutHorizontalOverflowAtXXLDynamicTypeOnSE() {
        for s in dataRichScenarios() {
            let wrapped = AnyView(ProgressView(state: .preview(s.scenario)).environment(\.dynamicTypeSize, .xxxLarge))
            assertNoHorizontalOverflow(wrapped, box: iPhoneSE, screenName: "Progress (\(s.name)) @ .xxxLarge")
        }
    }

    // MARK: Proof this assertion actually catches the regression it targets

    /// `ProgressView` has no known pre-fix commit to check out (unlike Phase
    /// 2's `PrivacyStepView`, which really did regress once). To satisfy "a
    /// regression test that can't fail is worthless," this reconstructs the
    /// SAME class of defect `GalleryOverflowVerificationTests` documents —
    /// one fixed-width child wider than the device, inside a `VStack` inside
    /// a vertical `ScrollView` — as a local stand-in, and asserts the
    /// measurement technique correctly reports it as broken. Not a
    /// production code change; `OversizedCardLayout` exists only in this
    /// test file, standing in for "what ProgressView would look like if a
    /// card ever hardcoded a width wider than the device."
    private struct OversizedCardLayout: View {
        var body: some View {
            ScrollView {
                VStack(spacing: Space.s6) {
                    Text("Am I gradually vaping less?").font(Typo.title1)
                    // Deliberately wider than any device box this file uses
                    // (widest is 402pt) — the exact shape of the Phase 1 bug.
                    Rectangle().fill(Palette.surface).frame(width: 900, height: 40)
                }
                .padding(.horizontal, Space.s5)
            }
        }
    }

    func testTheMeasurementWouldFailIfACardWereOversized() {
        let oversized = AnyView(OversizedCardLayout())
        let (host, window) = layOut(oversized, size: iPhoneSE.size)
        _ = window
        let extent = horizontalExtent(of: host.view)
        XCTAssertGreaterThan(
            extent.maxX, iPhoneSE.size.width,
            "sanity check failed: the oversized-card stand-in should measure as overflowing (right edge past "
            + "\(iPhoneSE.size.width)pt); if it doesn't, testDataRichScenariosFitWithoutHorizontalOverflow... "
            + "above cannot be trusted to catch a real regression"
        )
    }
}

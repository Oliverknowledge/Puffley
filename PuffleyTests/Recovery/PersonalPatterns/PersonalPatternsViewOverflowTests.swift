import XCTest
import SwiftUI
import UIKit
@testable import Puffley

/// Structural regression coverage for `PersonalPatternsView`'s no-horizontal-
/// overflow requirement (personal-patterns contract §8/§10: "no horizontal
/// overflow at any width; XXL Dynamic Type"). The screen is one vertical
/// `ScrollView` of cards (like `ProgressView`), so this reuses that suite's
/// technique rather than the craving `sizeThatFits` one: host the view in a real,
/// laid-out `UIWindow` and walk every laid-out, visible subview, taking its frame
/// in WINDOW coordinates via `convert(_:to:nil)`. A subview's frame reflects its
/// true laid-out size regardless of an ancestor's `clipsToBounds`, so a card that
/// overflows the width is caught even when it renders invisibly clipped — the
/// exact failure a vertical-only `ScrollView`'s `contentSize` hides.
///
/// Widths measured are the contract's 320pt and 440pt bounds (not the SE/17 Pro
/// device widths the craving/progress suites use) because §8 states the screen
/// must hold "at any width" and calls out 320/440 explicitly.
@MainActor
final class PersonalPatternsViewOverflowTests: XCTestCase {

    private struct WidthBox {
        let name: String
        let size: CGSize
    }

    private let narrow = WidthBox(name: "320pt", size: CGSize(width: 320, height: 900))
    private let wide = WidthBox(name: "440pt", size: CGSize(width: 440, height: 1000))

    // MARK: Laid-out hierarchy (Progress/Today convention)

    private func layOut(_ view: AnyView, size: CGSize) -> (host: UIHostingController<AnyView>, window: UIWindow) {
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.isHidden = false
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        // Second pass: SwiftUI's first layout in a fresh window can under-report.
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        return (host, window)
    }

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
        _ view: AnyView, box: WidthBox, screenName: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let (host, window) = layOut(view, size: box.size)
        _ = window // keep alive for the measurement
        let extent = horizontalExtent(of: host.view)
        XCTAssertGreaterThanOrEqual(
            extent.minX, -0.5,
            "\(screenName) at \(box.name): a subview's left edge is at \(extent.minX)pt, off the left of the window",
            file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            extent.maxX, box.size.width + 0.5,
            "\(screenName) at \(box.name) (\(Int(box.size.width))pt wide): a subview's right edge is at "
            + "\(extent.maxX)pt, past the \(Int(box.size.width))pt window — horizontal overflow/clipping",
            file: file, line: line
        )
    }

    // MARK: Every state, both widths

    private func scenarios() -> [(name: String, report: PersonalPatternsReport)] {
        [
            ("moderate+early", PersonalPatternsPreview.moderateReport),
            ("early", PersonalPatternsPreview.earlyReport),
            ("coldStart", PersonalPatternsPreview.coldStartReport),
            ("plansHonoured", PersonalPatternsPreview.plansHonouredReport),
            ("comparison", PersonalPatternsPreview.report(findings: [PersonalPatternsPreview.comparisonFinding])),
            ("empty", PersonalPatternsPreview.emptyReport),
        ]
    }

    private func view(_ report: PersonalPatternsReport) -> AnyView {
        AnyView(PersonalPatternsView(state: PersonalPatternsPreview.state(report)))
    }

    func testEveryStateFitsWithoutHorizontalOverflowAt320() {
        for s in scenarios() {
            assertNoHorizontalOverflow(view(s.report), box: narrow, screenName: "Patterns (\(s.name))")
        }
    }

    func testEveryStateFitsWithoutHorizontalOverflowAt440() {
        for s in scenarios() {
            assertNoHorizontalOverflow(view(s.report), box: wide, screenName: "Patterns (\(s.name))")
        }
    }

    // MARK: XXL Dynamic Type at the narrowest width — the worst case

    func testEveryStateFitsWithoutHorizontalOverflowAtXXLDynamicTypeOn320() {
        for s in scenarios() {
            let wrapped = AnyView(view(s.report).environment(\.dynamicTypeSize, .xxxLarge))
            assertNoHorizontalOverflow(wrapped, box: narrow, screenName: "Patterns (\(s.name)) @ .xxxLarge")
        }
    }

    // MARK: Proof the measurement actually catches the regression it targets

    /// The same class of defect the Progress suite guards against: one fixed-width
    /// child wider than the window, inside a `VStack` inside a vertical
    /// `ScrollView`. Exists only in this test file; asserts the technique reports
    /// it as broken, so the tests above cannot silently pass on a real overflow.
    private struct OversizedCardLayout: View {
        var body: some View {
            ScrollView {
                VStack(spacing: Space.s6) {
                    Text("Your patterns").font(Typo.title1)
                    Rectangle().fill(Palette.surface).frame(width: 900, height: 40)
                }
                .padding(.horizontal, Space.s5)
            }
        }
    }

    func testTheMeasurementWouldFailIfACardWereOversized() {
        let (host, window) = layOut(AnyView(OversizedCardLayout()), size: narrow.size)
        _ = window
        let extent = horizontalExtent(of: host.view)
        XCTAssertGreaterThan(
            extent.maxX, narrow.size.width,
            "sanity check failed: the oversized-card stand-in should measure as overflowing (right edge past "
            + "\(narrow.size.width)pt); if it doesn't, the overflow tests above cannot be trusted"
        )
    }
}

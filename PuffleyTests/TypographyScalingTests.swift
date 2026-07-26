import XCTest
import SwiftUI
import UIKit
@testable import Puffley

/// Proves the shared `Typo` scale genuinely responds to Dynamic Type — the
/// coverage that was missing while every style was a fixed-size
/// `Font.system(size:)` (which does NOT scale). Each assertion here would have
/// failed against that old foundation: it measures the same string at the
/// default content size and again at an accessibility size and requires the
/// accessibility rendering to be materially taller.
///
/// See `docs/phase-1-api-contract.md` §A2 and `docs/ui-spec.md` §2.
@MainActor
final class TypographyScalingTests: XCTestCase {

    /// Natural height of a string rendered with `font`, wrapped to `width`, at a
    /// given Dynamic Type size. Detached `UIHostingController` — no window.
    private func height(_ text: some View, at size: DynamicTypeSize, width: CGFloat = 240) -> CGFloat {
        let host = UIHostingController(rootView: AnyView(text.environment(\.dynamicTypeSize, size)))
        return host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }

    private func assertScales(_ font: Font, name: String, file: StaticString = #filePath, line: UInt = #line) {
        // A multi-word string so growth shows up as extra wrapped lines / height.
        let sample = Text("The quick brown fox jumps over the lazy dog").font(font)
        let base = height(sample, at: .large)                 // default content size
        let big = height(sample, at: .accessibility5)         // largest accessibility size
        XCTAssertGreaterThan(
            big, base,
            "\(name) must grow with Dynamic Type: height at .accessibility5 (\(big)pt) was not greater than at "
            + "default (\(base)pt) — a fixed-size Font.system(size:) regression",
            file: file, line: line
        )
    }

    func testEveryTypoStyleScalesWithDynamicType() {
        assertScales(Typo.displayXL, name: "displayXL")
        assertScales(Typo.display, name: "display")
        assertScales(Typo.bodyEmphasis, name: "bodyEmphasis")
        assertScales(Typo.title1, name: "title1")
        assertScales(Typo.title2, name: "title2")
        assertScales(Typo.headline, name: "headline")
        assertScales(Typo.body, name: "body")
        assertScales(Typo.callout, name: "callout")
        assertScales(Typo.subhead, name: "subhead")
        assertScales(Typo.footnote, name: "footnote")
        assertScales(Typo.caption, name: "caption")
        assertScales(Typo.buttonLabel, name: "buttonLabel")
    }

    /// The hero numeral scales too (it's `@ScaledMetric` relative to
    /// `.largeTitle`), but within a documented cap — so it must grow from the
    /// default size yet not grow without bound. A single glyph avoids wrapping
    /// so the height delta reflects the font size itself.
    func testHeroNumeralScalesButIsConstrained() {
        let numeral = Text("8").heroNumeralFont()
        let base = height(numeral, at: .large, width: 320)
        let big = height(numeral, at: .accessibility5, width: 320)
        XCTAssertGreaterThan(big, base, "hero numeral must scale up for accessibility sizes")
        // Cap is 96pt vs a 64pt base — under ~1.6× growth on the glyph height.
        XCTAssertLessThan(big, base * 1.7, "hero numeral scaling must stay within its documented cap")
    }
}

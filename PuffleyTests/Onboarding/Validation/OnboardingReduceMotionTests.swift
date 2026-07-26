import XCTest
import SwiftUI
@testable import Puffley

/// Reduce Motion coverage for the projection reveals (`docs/ui-spec-v2.md` §6).
///
/// The redesign's motion is decorative and always degrades to an instant state
/// under Reduce Motion: `ProjectionNumber` **jumps** straight to its value
/// (no 0→value count-up), and the page entrance / press scale suppress their
/// offset and animation.
///
/// **Why the jump itself is not unit-tested here — two hard limits, both
/// established empirically, not assumed:**
///  1. The behaviour is gated on `@Environment(\.accessibilityReduceMotion)`,
///     a **read-only** environment value with no setter — `.environment(_:_:)`
///     rejects its key path at compile time, so the Reduce-Motion branch cannot
///     be injected in a unit test.
///  2. `ProjectionNumber`'s animated value lives in private `@State`
///     (`displayed`) driven by an async `.task`, and its merged accessibility
///     element is exposed through the hosting view's `UIAccessibilityContainer`
///     methods rather than a plain `accessibilityLabel`/subview — not
///     synchronously readable from XCTest.
///
/// So the visual "jump vs. count-up" and the VoiceOver announcement are covered
/// **visually in the Task 2 validation matrix**, not here. What this file pins
/// is the deterministic surface that a future refactor could silently break:
/// the motion token that the count-up path depends on, and that the reveal
/// lays out at a finite, non-zero size (i.e. it renders) at both the default
/// and largest Dynamic Type sizes.
@MainActor
final class OnboardingReduceMotionTests: XCTestCase {

    /// A zero/negative count-up duration would divide-by-zero or skip the
    /// Reduce-Motion-off animation entirely; pin it strictly positive.
    func testCountUpDurationIsPositive() {
        XCTAssertGreaterThan(Motion.countUpDuration, 0)
    }

    /// The projection numeral must lay out to a finite, non-zero size — a
    /// smoke test that the reveal renders (it is the centrepiece of the
    /// bad-news / good-news / plan-reveal steps) rather than collapsing.
    func testProjectionNumberRendersAtFiniteSize() {
        let host = UIHostingController(rootView: ProjectionNumber(value: 21_900, unit: "puffs a year"))
        let size = host.sizeThatFits(in: CGSize(width: 320, height: CGFloat.greatestFiniteMagnitude))
        XCTAssertGreaterThan(size.width, 0)
        XCTAssertGreaterThan(size.height, 0)
        XCTAssertLessThanOrEqual(size.width, 321, "the numeral must fit the 320pt SE width")
        XCTAssertTrue(size.width.isFinite && size.height.isFinite)
    }

    func testProjectionNumberRendersAtLargestDynamicType() {
        let host = UIHostingController(
            rootView: ProjectionNumber(value: 21_900, unit: "puffs a year")
                .environment(\.dynamicTypeSize, .accessibility5)
        )
        let size = host.sizeThatFits(in: CGSize(width: 320, height: CGFloat.greatestFiniteMagnitude))
        XCTAssertGreaterThan(size.height, 0)
        XCTAssertLessThanOrEqual(size.width, 321, "the numeral must still fit 320pt at accessibility5")
    }
}

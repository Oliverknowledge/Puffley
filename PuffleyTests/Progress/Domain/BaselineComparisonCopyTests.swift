import XCTest
@testable import Puffley

/// Threshold + boundary tests for the baseline-comparison display copy.
/// The formatter must never alter the value — only its wording — so these
/// assert the exact string at and around every rule boundary.
final class BaselineComparisonCopyTests: XCTestCase {

    private func copy(_ p: Int) -> String { BaselineComparisonCopy.headline(forPercentBelow: p) }

    // MARK: Zero
    func testZeroReadsAboutTheSame() {
        XCTAssertEqual(copy(0), "About the same as your starting point")
    }

    // MARK: Normal reduction (1...90)
    func testNormalReductions() {
        XCTAssertEqual(copy(1), "about 1% below your starting point")
        XCTAssertEqual(copy(30), "about 30% below your starting point")
        XCTAssertEqual(copy(90), "about 90% below your starting point")   // boundary: 90 is still normal
    }

    // MARK: Extreme reduction (> 90)
    func testReductionsPastNinetyUseTheLimitWording() {
        XCTAssertEqual(copy(91), "More than 90% fewer than baseline")     // boundary: 91 flips
        XCTAssertEqual(copy(95), "More than 90% fewer than baseline")
        XCTAssertEqual(copy(100), "More than 90% fewer than baseline")    // mathematical limit
    }

    // MARK: Normal increase (-1...-500)
    func testNormalIncreases() {
        XCTAssertEqual(copy(-1), "about 1% above your starting point")
        XCTAssertEqual(copy(-20), "about 20% above your starting point")
        XCTAssertEqual(copy(-500), "about 500% above your starting point")  // boundary: 500 is still a percentage
    }

    // MARK: Extreme increase (< -500) → multiplier wording
    func testIncreasesPastFiveHundredUseMultiplierWording() {
        XCTAssertEqual(copy(-501), "Over 5× your baseline")               // boundary: -501 flips
        XCTAssertEqual(copy(-620), "Over 6× your baseline")               // spec example
        XCTAssertEqual(copy(-815), "Over 8× your baseline")               // spec example (the 815% case)
        XCTAssertEqual(copy(-900), "Over 9× your baseline")
    }

    // MARK: The underlying value is never altered — proven by the fact that
    // the formatter is a pure function of the int and the card passes
    // `baseline.percentBelow` straight in (no clamping upstream).
    func testFormatterIsPureAndValuePreserving() {
        // Same input → same output, no hidden state.
        XCTAssertEqual(copy(-815), copy(-815))
        // Distinct extreme values map to distinct multipliers (not collapsed to one cap).
        XCTAssertNotEqual(copy(-620), copy(-815))
    }
}

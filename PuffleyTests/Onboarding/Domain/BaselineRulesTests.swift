import XCTest
@testable import Puffley

/// Covers `BaselineRules`, `BaselineValidation` and `EstimateHelper`
/// against contract B2 and the Onboarding acceptance criteria.
final class BaselineRulesTests: XCTestCase {

    // MARK: BaselineRules.validate

    func testEmptyStringIsEmpty() {
        XCTAssertEqual(BaselineRules.validate(""), .empty)
    }

    func testWhitespaceOnlyIsEmpty() {
        XCTAssertEqual(BaselineRules.validate("   "), .empty)
    }

    func testZeroIsBelowMinimum() {
        XCTAssertEqual(BaselineRules.validate("0"), .belowMinimum)
    }

    func testOneIsValid() {
        XCTAssertEqual(BaselineRules.validate("1"), .valid(1))
    }

    func testFiveHundredIsValid() {
        XCTAssertEqual(BaselineRules.validate("500"), .valid(500))
    }

    func testFiveHundredAndOneIsAboveMaximum() {
        XCTAssertEqual(BaselineRules.validate("501"), .aboveMaximum)
    }

    func testNegativeIsBelowMinimum() {
        XCTAssertEqual(BaselineRules.validate("-5"), .belowMinimum)
    }

    func testNonNumericIsRejected() {
        let result = BaselineRules.validate("abc")
        XCTAssertFalse(result.isValid)
    }

    func testLeadingAndTrailingWhitespaceIsTrimmed() {
        XCTAssertEqual(BaselineRules.validate("  60  "), .valid(60))
    }

    func testMessageIsNilForValidAndEmpty() {
        XCTAssertNil(BaselineValidation.empty.message)
        XCTAssertNil(BaselineValidation.valid(60).message)
    }

    func testMessageIsPresentForOutOfRange() {
        XCTAssertNotNil(BaselineValidation.belowMinimum.message)
        XCTAssertNotNil(BaselineValidation.aboveMaximum.message)
    }

    // MARK: BaselineRules.clamp

    func testClampBoundsToRange() {
        XCTAssertEqual(BaselineRules.clamp(0), 1)
        XCTAssertEqual(BaselineRules.clamp(2500), 500)
        XCTAssertEqual(BaselineRules.clamp(60), 60)
    }

    // MARK: EstimateHelper — [FIX] 50 x 50 must not yield 2500

    func testMaxTimesMaxPuffsClampsToUpperBound() {
        XCTAssertEqual(EstimateHelper.product(timesPerDay: 50, puffsPerTime: 50), 500)
    }

    func testMinTimesMinPuffsIsOne() {
        XCTAssertEqual(EstimateHelper.product(timesPerDay: 1, puffsPerTime: 1), 1)
    }

    func testOrdinaryProductIsUnclamped() {
        XCTAssertEqual(EstimateHelper.product(timesPerDay: 10, puffsPerTime: 5), 50)
    }

    func testInputsBeyondTheirOwnRangeAreClampedBeforeMultiplying() {
        // 100 clamps to 50 on each side; the product (2500) then clamps to 500.
        XCTAssertEqual(EstimateHelper.product(timesPerDay: 100, puffsPerTime: 100), 500)
    }

    func testEstimateHelperRangesAreOneToFifty() {
        XCTAssertEqual(EstimateHelper.timesPerDayRange, 1...50)
        XCTAssertEqual(EstimateHelper.puffsPerTimeRange, 1...50)
    }
}

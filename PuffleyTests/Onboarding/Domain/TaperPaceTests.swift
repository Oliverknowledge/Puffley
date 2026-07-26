import XCTest
@testable import Puffley

/// Preset rate mapping must be exactly 0.05 / 0.10 / 0.15 — never
/// approximated, never hardwired elsewhere (integration gate #4 greps for
/// these literals outside this file).
final class TaperPaceTests: XCTestCase {

    func testPresetRatesAreExact() {
        XCTAssertEqual(TaperPace.gentle.weeklyReductionRate, 0.05)
        XCTAssertEqual(TaperPace.steady.weeklyReductionRate, 0.10)
        XCTAssertEqual(TaperPace.faster.weeklyReductionRate, 0.15)
    }

    func testStandardIsSteady() {
        XCTAssertEqual(TaperPace.standard, .steady)
    }

    func testAllThreeCasesExist() {
        XCTAssertEqual(TaperPace.allCases.count, 3)
        XCTAssertEqual(Set(TaperPace.allCases), Set([.gentle, .steady, .faster]))
    }
}

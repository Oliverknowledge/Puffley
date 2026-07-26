import XCTest
@testable import Puffley

/// `MomentFacts` derives the optional descriptive facts for the "Talk it through"
/// packet from the user's own resolved history (craving-recommendation §8). It
/// must be descriptive-only and return `nil` on thin data (M4), so no line can
/// cite a fact the evidence can't support.
final class MomentFactsTests: XCTestCase {

    private let start = Date(timeIntervalSince1970: 1_704_110_400)

    /// A resolved craving of `seconds` duration, `offsetDays` before the reference.
    private func resolved(_ seconds: TimeInterval, outcome: CravingOutcome = .resisted,
                          daysAgo: Double = 0) -> Craving {
        let began = start.addingTimeInterval(-daysAgo * 86_400)
        return Craving(timestamp: began, delayMinutes: 5, startedAt: began,
                       endedAt: began.addingTimeInterval(seconds), outcome: outcome)
    }

    // MARK: typicalCravingSeconds

    func testTypicalIsNilBelowMinSamples() {
        let cravings = [resolved(120), resolved(180)]  // only 2, min is 3
        XCTAssertNil(MomentFacts.typicalCravingSeconds(cravings: cravings))
    }

    func testTypicalMedianOfOddCount() {
        let cravings = [resolved(60), resolved(300), resolved(120)]  // sorted: 60,120,300
        XCTAssertEqual(MomentFacts.typicalCravingSeconds(cravings: cravings), 120)
    }

    func testTypicalMedianOfEvenCountAveragesMiddleTwo() {
        let cravings = [resolved(60), resolved(120), resolved(200), resolved(300)]  // (120+200)/2
        XCTAssertEqual(MomentFacts.typicalCravingSeconds(cravings: cravings), 160)
    }

    func testTypicalIgnoresUnresolvedAndOpenAndNonPositive() {
        var open = resolved(120); open.endedAt = nil                 // no end → excluded
        var unresolved = resolved(120); unresolved.outcome = nil     // not resolved → excluded
        let zero = Craving(timestamp: start, delayMinutes: 5, startedAt: start,
                           endedAt: start, outcome: .resisted)       // 0s → excluded
        // Only the three real ones remain → median 120.
        let cravings = [open, unresolved, zero, resolved(60), resolved(120), resolved(300)]
        XCTAssertEqual(MomentFacts.typicalCravingSeconds(cravings: cravings), 120)
    }

    // MARK: recentPassRate

    func testPassRateIsNilBelowMinSamples() {
        let cravings = [resolved(120), resolved(120)]  // 2 < 3
        XCTAssertNil(MomentFacts.recentPassRate(cravings: cravings))
    }

    func testPassRateCountsResistedOverTotal() {
        let cravings = [resolved(120, outcome: .resisted), resolved(120, outcome: .gaveIn),
                        resolved(120, outcome: .resisted)]
        let rate = MomentFacts.recentPassRate(cravings: cravings)
        XCTAssertEqual(rate, PassRateFacts(passed: 2, total: 3))
    }

    func testPassRateUsesMostRecentWindowByStartedAt() {
        // 12 resolved cravings; the 10 most recent (daysAgo 0…9) are all passes,
        // the 2 oldest (daysAgo 10,11) are lapses and must fall outside the window.
        var cravings: [Craving] = (0..<10).map { resolved(120, outcome: .resisted, daysAgo: Double($0)) }
        cravings += [resolved(120, outcome: .gaveIn, daysAgo: 10),
                     resolved(120, outcome: .gaveIn, daysAgo: 11)]
        let rate = MomentFacts.recentPassRate(cravings: cravings, window: 10)
        XCTAssertEqual(rate, PassRateFacts(passed: 10, total: 10))
    }

    func testPassRateIgnoresUnresolved() {
        var unresolved = resolved(120); unresolved.outcome = nil
        let cravings = [unresolved, resolved(120, outcome: .resisted),
                        resolved(120, outcome: .gaveIn), resolved(120, outcome: .resisted)]
        XCTAssertEqual(MomentFacts.recentPassRate(cravings: cravings), PassRateFacts(passed: 2, total: 3))
    }
}

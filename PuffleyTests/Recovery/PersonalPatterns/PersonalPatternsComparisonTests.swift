import XCTest
@testable import Puffley

/// Agent A — prepared-vs-unprepared comparison rules (personal-patterns contract §4):
/// both arms must qualify, ties are flagged (never ranked), and unstable logging
/// suppresses the comparison entirely.
final class PersonalPatternsComparisonTests: XCTestCase {

    private let cal = PPFixtures.utc

    private func comparisonFinding(_ cravings: [Craving], nowDay: Int) -> PersonalPatternFinding? {
        PersonalPatternsEngine.report(cravings: cravings, now: PPFixtures.now(day: nowDay), calendar: cal)
            .findings.first { $0.kind == .preparedComparison }
    }

    func testBothArmsQualifiedShowsNeutralComparison() {
        // Prepared: 5 of 5 passed (1.0). Unprepared: 1 of 5 passed (0.2). Δ = 0.8 > tieMargin.
        var cravings = (0..<5).map { PPFixtures.craving(day: $0, hour: 9, used: .hold, outcome: .resisted, wasPrepared: true) }
        cravings += (0..<5).map { i in
            PPFixtures.craving(day: i, hour: 16, used: .hold, outcome: i == 0 ? .resisted : .gaveIn, wasPrepared: false)
        }
        let f = try! XCTUnwrap(comparisonFinding(cravings, nowDay: 6))
        let c = try! XCTUnwrap(f.comparison)
        XCTAssertEqual(c.aPassed, 5); XCTAssertEqual(c.aTotal, 5)
        XCTAssertEqual(c.bPassed, 1); XCTAssertEqual(c.bTotal, 5)
        XCTAssertNil(f.limitationReason)     // not a tie
    }

    func testCloseArmsAreFlaggedTiedNeverRanked() {
        // Prepared: 3 of 5 (0.6). Unprepared: 4 of 6 (0.667). Δ ≈ 0.067 ≤ tieMargin(0.15).
        var cravings = (0..<5).map { i in
            PPFixtures.craving(day: i, hour: 9, used: .hold, outcome: i < 3 ? .resisted : .gaveIn, wasPrepared: true)
        }
        cravings += (0..<6).map { i in
            PPFixtures.craving(day: i, hour: 16, used: .hold, outcome: i < 4 ? .resisted : .gaveIn, wasPrepared: false)
        }
        let f = try! XCTUnwrap(comparisonFinding(cravings, nowDay: 6))
        XCTAssertEqual(f.limitationReason, .tiedResults)
    }

    func testOneArmShortSuppressesComparison() {
        // Prepared only 2 (< minComparisonSamplesPerArm 3) → no comparison.
        var cravings = (0..<2).map { PPFixtures.craving(day: $0, used: .hold, outcome: .resisted, wasPrepared: true) }
        cravings += (0..<5).map { PPFixtures.craving(day: $0, hour: 16, used: .hold, outcome: .resisted, wasPrepared: false) }
        XCTAssertNil(comparisonFinding(cravings, nowDay: 6))
    }

    func testUnstableLoggingSuppressesComparison() {
        // Dense earlier half, sparse recent tail over a 21-day span → RecoveryEngine
        // reports `.unstable`, which must suppress the comparison even though both
        // arms qualify.
        var cravings: [Craving] = []
        for day in 0..<10 {   // earlier half: one per day, alternating arms
            cravings.append(PPFixtures.craving(day: day, hour: 9, used: .hold,
                                               outcome: .resisted, wasPrepared: day % 2 == 0))
        }
        // recent tail: only two logged days across days 10…20.
        cravings.append(PPFixtures.craving(day: 10, hour: 9, used: .hold, outcome: .gaveIn, wasPrepared: true))
        cravings.append(PPFixtures.craving(day: 11, hour: 9, used: .hold, outcome: .gaveIn, wasPrepared: false))

        // Sanity: both arms are ≥ 3 so only the stability guard can suppress it.
        let prepared = cravings.filter { $0.wasPrepared }.count
        let unprepared = cravings.filter { !$0.wasPrepared }.count
        XCTAssertGreaterThanOrEqual(prepared, 3)
        XCTAssertGreaterThanOrEqual(unprepared, 3)

        let insight = RecoveryEngine.insight(puffs: [], cravings: cravings, now: PPFixtures.now(day: 20), calendar: cal)
        XCTAssertEqual(insight.loggingConsistency, .unstable, "fixture must actually be unstable")
        XCTAssertNil(comparisonFinding(cravings, nowDay: 20))
    }
}

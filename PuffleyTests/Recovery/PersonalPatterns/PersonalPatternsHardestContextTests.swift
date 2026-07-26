import XCTest
@testable import Puffley

/// Agent A — the "harder lately" context (personal-patterns contract §4): most
/// resolved cravings in the recency window with a low pass rate, gated by
/// `minRecencyAttempts`, observational only, at most one. Cravings use `usedKind ==
/// nil` so nothing else competes in `findings`.
final class PersonalPatternsHardestContextTests: XCTestCase {

    private let cal = PPFixtures.utc

    private func hardest(_ cravings: [Craving], nowDay: Int) -> PersonalPatternFinding? {
        PersonalPatternsEngine.report(cravings: cravings, now: PPFixtures.now(day: nowDay), calendar: cal)
            .findings.first { $0.kind == .hardestContext }
    }

    func testIdentifiesLowPassContextInWindow() {
        // work: 1 of 5 passed (0.2) → low. social: 5 of 5 (1.0) → not.
        var cravings = (5...9).map { day in
            PPFixtures.craving(day: day, trigger: .work, used: nil, outcome: day == 5 ? .resisted : .gaveIn)
        }
        cravings += (5...9).map { PPFixtures.craving(day: $0, hour: 14, trigger: .social, used: nil, outcome: .resisted) }
        let f = try! XCTUnwrap(hardest(cravings, nowDay: 13))
        XCTAssertEqual(f.contextLabel, "work-related")
        XCTAssertEqual(f.passedCount, 1)
        XCTAssertEqual(f.totalCount, 5)
        XCTAssertEqual(f.id, "hardestContext|work|")
    }

    func testAtMostOneHardestContext() {
        // Two low-pass contexts; work has more in-window records so it wins alone.
        var cravings = (2...7).map { PPFixtures.craving(day: $0, trigger: .work, used: nil, outcome: .gaveIn) }   // 6, rate 0
        cravings += (2...5).map { PPFixtures.craving(day: $0, hour: 15, trigger: .stress, used: nil, outcome: .gaveIn) } // 4, rate 0
        let all = PersonalPatternsEngine.report(cravings: cravings, now: PPFixtures.now(day: 10), calendar: cal)
            .findings.filter { $0.kind == .hardestContext }
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.contextLabel, "work-related")
    }

    func testBelowRecencyAttemptsIsNotFlagged() {
        let cravings = (5...7).map { PPFixtures.craving(day: $0, trigger: .work, used: nil, outcome: .gaveIn) } // 3 < 4
        XCTAssertNil(hardest(cravings, nowDay: 13))
    }

    func testHighPassRateIsNotFlagged() {
        // 4 in-window, 3 passed (0.75 ≥ 0.5) → not "harder".
        let cravings = (5...8).map { day in
            PPFixtures.craving(day: day, trigger: .work, used: nil, outcome: day == 8 ? .gaveIn : .resisted)
        }
        XCTAssertNil(hardest(cravings, nowDay: 13))
    }

    func testOutsideRecencyWindowIsExcluded() {
        // Five low-pass work cravings on days 0…4, now day 20 → window starts day 6,
        // so all are excluded and nothing is flagged.
        let old = (0...4).map { PPFixtures.craving(day: $0, trigger: .work, used: nil, outcome: .gaveIn) }
        XCTAssertNil(hardest(old, nowDay: 20))

        // Add four recent low-pass work cravings → now it qualifies on those alone.
        let recent = (15...18).map { PPFixtures.craving(day: $0, trigger: .work, used: nil, outcome: .gaveIn) }
        let f = try! XCTUnwrap(hardest(old + recent, nowDay: 20))
        XCTAssertEqual(f.totalCount, 4)
    }
}

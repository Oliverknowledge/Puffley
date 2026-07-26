import XCTest
@testable import Puffley

/// Agent A — plans-honoured (personal-patterns contract §5, P5). Follow-through is a
/// separate truth from the vaping outcome: a `.followed` + `.gaveIn` moment counts
/// toward plans-honoured AND is a non-pass in the rates.
final class PersonalPatternsPlansHonouredTests: XCTestCase {

    private let cal = PPFixtures.utc

    private func report(_ cravings: [Craving], nowDay: Int = 10) -> PersonalPatternsReport {
        PersonalPatternsEngine.report(cravings: cravings, now: PPFixtures.now(day: nowDay), calendar: cal)
    }

    func testFollowThroughIsSeparateFromOutcome() {
        // 10 prepared social+delay:5 moments, ALL vaped (.gaveIn); 8 followed the plan,
        // 2 did not. Plans-honoured records 8/10; the rate records 0 passed of 10.
        let cravings = (0..<10).map { i in
            PPFixtures.craving(day: i % 5, hour: 9 + i, trigger: .social, used: .delay(minutes: 5),
                               outcome: .gaveIn, wasPrepared: true,
                               plan: i < 8 ? .followed : .notFollowed)
        }
        let r = report(cravings)
        let summary = try! XCTUnwrap(r.plansHonoured)
        XCTAssertEqual(summary.followed, 8)
        XCTAssertEqual(summary.preparedTotal, 10)
        XCTAssertEqual(summary.windowLabel, "the past two weeks")

        let finding = try! XCTUnwrap(r.findings.first { $0.kind == .contextIntervention })
        XCTAssertEqual(finding.totalCount, 10)
        XCTAssertEqual(finding.passedCount, 0, "following the plan is not the same as passing")
    }

    func testPartialIsCounted() {
        let cravings = (0..<6).map { i -> Craving in
            let plan: PlanFollowThrough = i < 3 ? .followed : (i < 5 ? .partial : .notFollowed)
            return PPFixtures.craving(day: i, trigger: .stress, used: .hold, outcome: .resisted,
                                      wasPrepared: true, plan: plan)
        }
        let summary = try! XCTUnwrap(report(cravings).plansHonoured)
        XCTAssertEqual(summary.followed, 3)
        XCTAssertEqual(summary.partial, 2)
        XCTAssertEqual(summary.preparedTotal, 6)
    }

    func testNotApplicableMomentsAreExcluded() {
        var cravings = (0..<4).map { PPFixtures.craving(day: $0, used: .hold, wasPrepared: true, plan: .followed) }
        // Unprepared moments (notApplicable) must never enter preparedTotal.
        cravings += (0..<5).map { PPFixtures.craving(day: $0, hour: 16, used: .hold, plan: .notApplicable) }
        let summary = try! XCTUnwrap(report(cravings).plansHonoured)
        XCTAssertEqual(summary.preparedTotal, 4)
        XCTAssertEqual(summary.followed, 4)
    }

    func testOutsideWindowExcludedAndNilWhenNoneInWindow() {
        // Prepared moments only on days 0…2, now day 30 → window starts day 16.
        let cravings = (0..<3).map { PPFixtures.craving(day: $0, used: .hold, wasPrepared: true, plan: .followed) }
        XCTAssertNil(report(cravings, nowDay: 30).plansHonoured)
    }

    func testNilWhenNoPreparedMoments() {
        let cravings = (0..<4).map { PPFixtures.craving(day: $0, used: .hold, outcome: .resisted) }
        XCTAssertNil(report(cravings).plansHonoured)
    }
}

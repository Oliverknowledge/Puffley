import XCTest
@testable import Puffley

/// Agent A — aggregation, tier boundaries, cold-start suppression, and determinism
/// for `PersonalPatternsEngine` (personal-patterns contract §3, §4, §10). Fixed
/// `now`/`calendar`; every number is derived from the crafted records.
final class PersonalPatternsAggregationTests: XCTestCase {

    private let cal = PPFixtures.utc

    private func report(_ cravings: [Craving], nowDay: Int = 30) -> PersonalPatternsReport {
        PersonalPatternsEngine.report(cravings: cravings, now: PPFixtures.now(day: nowDay), calendar: cal)
    }

    // MARK: - Rate aggregation

    func testPassedTotalDistinctDaysAreCounted() {
        // 9 social + delay:5 cravings: 6 resisted, 3 gaveIn, across 8 distinct days
        // (two land on day 0, the rest on days 1…7).
        var cravings: [Craving] = []
        cravings.append(PPFixtures.craving(day: 0, hour: 8, trigger: .social, used: .delay(minutes: 5), outcome: .resisted))
        cravings.append(PPFixtures.craving(day: 0, hour: 20, trigger: .social, used: .delay(minutes: 5), outcome: .resisted))
        for day in 1...5 {
            cravings.append(PPFixtures.craving(day: day, trigger: .social, used: .delay(minutes: 5), outcome: .resisted))
        }
        // day 1…5 gives 5 more resisted → 7 resisted so far; trim to 6 by flipping one.
        cravings[cravings.count - 1] = PPFixtures.craving(day: 5, trigger: .social, used: .delay(minutes: 5), outcome: .gaveIn)
        cravings.append(PPFixtures.craving(day: 6, trigger: .social, used: .delay(minutes: 5), outcome: .gaveIn))
        cravings.append(PPFixtures.craving(day: 7, trigger: .social, used: .delay(minutes: 5), outcome: .gaveIn))

        let r = report(cravings)
        let f = try! XCTUnwrap(r.findings.first { $0.kind == .contextIntervention })
        XCTAssertEqual(f.totalCount, 9)
        XCTAssertEqual(f.passedCount, 6)
        XCTAssertEqual(f.distinctDays, 8)
        XCTAssertEqual(f.contextLabel, "social")
        XCTAssertEqual(f.interventionLabel, "a five-minute pause")
        XCTAssertEqual(f.id, "contextIntervention|social|delay:5")
        XCTAssertEqual(f.confidence, .moderate)  // 9 ≥ 6 and 8 ≥ 3
    }

    func testUnresolvedCravingsExcludedFromRates() {
        var cravings = (0..<6).map { PPFixtures.craving(day: $0, trigger: .work, used: .hold, outcome: .resisted) }
        // Three unresolved (outcome nil) in the same context must not count.
        cravings += (0..<3).map { PPFixtures.craving(day: $0, hour: 15, trigger: .work, used: .hold, outcome: nil) }
        let r = report(cravings)
        let f = try! XCTUnwrap(r.findings.first { $0.kind == .contextIntervention })
        XCTAssertEqual(f.totalCount, 6)
        XCTAssertEqual(f.passedCount, 6)
    }

    // MARK: - Tier boundaries (contract §4)

    /// n identical-context resolved cravings on `days` distinct days.
    private func group(count n: Int, days: Int, resisted: Int) -> [Craving] {
        precondition(days <= n)
        return (0..<n).map { i in
            let day = i % days
            let outcome: CravingOutcome = i < resisted ? .resisted : .gaveIn
            return PPFixtures.craving(day: day, hour: 9 + i, trigger: .boredom, used: .delay(minutes: 5), outcome: outcome)
        }
    }

    func testBelowEarlyAttemptsIsSuppressed() {
        let r = report(group(count: 2, days: 2, resisted: 2))   // 2 < minAttemptsEarly(3)
        XCTAssertTrue(r.findings.isEmpty)
        let l = try! XCTUnwrap(r.learning.first)
        XCTAssertEqual(l.attemptsSoFar, 2)
        XCTAssertEqual(l.attemptsNeeded, 1)                     // 3 − 2
        XCTAssertEqual(l.contextLabel, "restless")
    }

    func testThreeAttemptsTwoDaysIsEarly() {
        let r = report(group(count: 3, days: 2, resisted: 2))
        XCTAssertEqual(r.findings.first?.confidence, .early)
        XCTAssertTrue(r.learning.isEmpty)
    }

    func testThreeAttemptsOneDayIsSuppressedByDistinctDayGate() {
        let r = report(group(count: 3, days: 1, resisted: 2))   // distinct days 1 < 2
        XCTAssertTrue(r.findings.isEmpty)
        let l = try! XCTUnwrap(r.learning.first)
        XCTAssertEqual(l.attemptsSoFar, 3)
        XCTAssertEqual(l.attemptsNeeded, 0)                     // count gate met, day gate not
    }

    func testFiveAttemptsIsEarlyNotModerate() {
        let r = report(group(count: 5, days: 3, resisted: 3))   // 5 < minAttemptsModerate(6)
        XCTAssertEqual(r.findings.first?.confidence, .early)
    }

    func testSixAttemptsThreeDaysIsModerate() {
        let r = report(group(count: 6, days: 3, resisted: 4))
        XCTAssertEqual(r.findings.first?.confidence, .moderate)
    }

    func testSixAttemptsTwoDaysStaysEarly() {
        let r = report(group(count: 6, days: 2, resisted: 4))   // days 2 < minDistinctDaysModerate(3)
        XCTAssertEqual(r.findings.first?.confidence, .early)
    }

    // MARK: - Determinism

    func testIdenticalInputsProduceIdenticalReports() {
        let cravings = group(count: 6, days: 3, resisted: 4)
            + [PPFixtures.craving(day: 2, trigger: .stress, used: .hold, outcome: .gaveIn, wasPrepared: true, plan: .followed)]
        let a = report(cravings)
        let b = report(cravings)
        XCTAssertEqual(a, b)
    }

    func testEmptyHistoryIsEmptyReport() {
        let r = report([])
        XCTAssertTrue(r.findings.isEmpty)
        XCTAssertTrue(r.learning.isEmpty)
        XCTAssertNil(r.plansHonoured)
        XCTAssertNil(r.observationStart)
        XCTAssertEqual(r.distinctDays, 0)
    }
}

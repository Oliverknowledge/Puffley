import XCTest
@testable import Puffley

/// §2 Gate 2 (dominance): BOTH `c1 ≥ 1.5·c2` AND `c1 − c2 ≥ 3`. A tie fails the
/// ratio and is suppressed; the tie-break for "which bucket is top" is the
/// earlier (lower startHour) bucket. Each boundary is isolated so exactly one
/// sub-condition decides the outcome.
final class RecoveryGate2Tests: XCTestCase {

    private let cal = RecoveryFixtures.utc
    private var now: Date { RecoveryFixtures.now(day: 13) } // span 14 from day 0

    // MARK: - ratio edge (1.5), margin held satisfied (c2 = 8)

    func testRatioBoundaryWithMarginSatisfied() throws {
        let runner = RecoveryFixtures.dailyPuffs(count: 8, hour: 8, startDay: 0) // c2 = 8

        // c1 = 12: 12 ≥ 1.5·8 = 12.0 (passes), margin 4 ≥ 3 (passes) → window.
        let pass = RecoveryFixtures.dailyPuffs(count: 12, hour: 16, startDay: 0) + runner
        let ip = RecoveryEngine.insight(puffs: pass, cravings: [], now: now, calendar: cal)
        XCTAssertNotNil(ip.riskWindow, "c1=12 sits exactly on the 1.5× ratio and passes")
        XCTAssertEqual(ip.riskWindow?.runnerUpCount, 8)

        // c1 = 11: 11 < 12.0 fails the ratio, though margin 3 ≥ 3 would pass.
        let fail = RecoveryFixtures.dailyPuffs(count: 11, hour: 16, startDay: 0) + runner
        let iF = RecoveryEngine.insight(puffs: fail, cravings: [], now: now, calendar: cal)
        XCTAssertEqual(iF.dataState, .sufficient, "enough data — only dominance is missing")
        XCTAssertNil(iF.riskWindow, "c1=11 fails the ratio alone")
        XCTAssertEqual(iF.confidence, .insufficient)
    }

    // MARK: - margin edge (3), ratio held satisfied (c2 = 2)

    func testMarginBoundaryWithRatioSatisfied() throws {
        // Filler buckets each hold exactly 2 events (= c2), on days 0 and 1.
        func fillers(hours: [Int]) -> [PuffEntry] {
            hours.flatMap { [RecoveryFixtures.puff(day: 0, hour: $0), RecoveryFixtures.puff(day: 1, hour: $0)] }
        }

        // c1 = 5, c2 = 2 → margin 3 ≥ 3 (passes), ratio 5 ≥ 3.0 (passes) → window.
        let pass = RecoveryFixtures.dailyPuffs(count: 5, hour: 16, startDay: 0)
            + fillers(hours: [0, 4, 8, 10, 20])
        let ip = RecoveryEngine.insight(puffs: pass, cravings: [], now: now, calendar: cal)
        XCTAssertEqual(ip.evidence.totalEvents, 15)
        XCTAssertEqual(ip.riskWindow?.eventCount, 5)
        XCTAssertEqual(ip.riskWindow?.runnerUpCount, 2, "margin 5−2 = 3 exactly clears the floor")

        // c1 = 4, c2 = 2 → margin 2 < 3 fails, though ratio 4 ≥ 3.0 passes.
        let fail = RecoveryFixtures.dailyPuffs(count: 4, hour: 16, startDay: 0)
            + fillers(hours: [0, 4, 8, 10, 20, 22])
        let iF = RecoveryEngine.insight(puffs: fail, cravings: [], now: now, calendar: cal)
        XCTAssertEqual(iF.dataState, .sufficient)
        XCTAssertNil(iF.riskWindow, "margin 4−2 = 2 < 3 fails Gate 2 alone")
    }

    // MARK: - exact tie is suppressed

    func testExactTieIsSuppressed() throws {
        // Two equal-max buckets (8 each): ratio 8 ≥ 1.5·8 = 12 fails → no window.
        let puffs = RecoveryFixtures.dailyPuffs(count: 8, hour: 8, startDay: 0)
            + RecoveryFixtures.dailyPuffs(count: 8, hour: 16, startDay: 0)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [], now: now, calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 16)
        XCTAssertEqual(insight.dataState, .sufficient, "sufficient data, but no single window dominates")
        XCTAssertNil(insight.riskWindow, "c1 == c2 fails the ratio and is naturally suppressed")
    }

    // MARK: - determinism under a near-tie

    func testTieBreakIsDeterministicAcrossOrderings() throws {
        let puffs = RecoveryFixtures.dailyPuffs(count: 8, hour: 8, startDay: 0)
            + RecoveryFixtures.dailyPuffs(count: 8, hour: 16, startDay: 0)
        let a = RecoveryEngine.insight(puffs: puffs, cravings: [], now: now, calendar: cal)
        let b = RecoveryEngine.insight(puffs: puffs.shuffled(), cravings: [], now: now, calendar: cal)
        XCTAssertEqual(a, b, "tie resolution (earlier bucket) is order-independent")
    }
}

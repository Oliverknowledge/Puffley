import XCTest
@testable import Puffley

/// §2 — confidence promotion (`.tentative` vs `.established`) and the `dataState`
/// ladder (`.empty` → `.sparse` → `.sufficient`), which is independent of
/// dominance.
final class RecoveryConfidenceTests: XCTestCase {

    private let cal = RecoveryFixtures.utc

    // MARK: - established requires BOTH c1 ≥ 2·c2 AND |E| ≥ 20

    func testEstablishedWhenStronglyDominantAndTwentyEvents() throws {
        let puffs = RecoveryFixtures.dailyPuffs(count: 16, hour: 16, startDay: 0)
            + RecoveryFixtures.dailyPuffs(count: 4, hour: 8, startDay: 0)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 15), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 20)
        XCTAssertNotNil(insight.riskWindow)
        XCTAssertEqual(insight.confidence, .established, "c1=16 ≥ 2·4 and |E|=20 ≥ 20")
    }

    func testTentativeWhenRatioBelowEstablishedThresholdDespiteEnoughEvents() throws {
        // c1 = 9, c2 = 5: dominant (≥1.5×) but 9 < 2·5, so it stays tentative
        // even though |E| = 20.
        let puffs = RecoveryFixtures.dailyPuffs(count: 9, hour: 16, startDay: 0)   // top
            + RecoveryFixtures.dailyPuffs(count: 5, hour: 8, startDay: 0)          // c2 = 5
            + RecoveryFixtures.dailyPuffs(count: 5, hour: 0, startDay: 0)          // filler = 5
            + [RecoveryFixtures.puff(day: 0, hour: 4)]                             // +1 → |E| 20
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 20)
        XCTAssertEqual(insight.riskWindow?.eventCount, 9)
        XCTAssertEqual(insight.confidence, .tentative, "9 < 2·5 keeps it tentative regardless of |E|")
    }

    func testTentativeWhenFewerThanTwentyEventsDespiteStrongRatio() throws {
        // c1 = 8, c2 = 2: ratio easily clears 2×, but |E| = 16 < 20 → tentative.
        let puffs = RecoveryFixtures.dailyPuffs(count: 8, hour: 16, startDay: 0)
            + [0, 4, 10, 20].flatMap {
                [RecoveryFixtures.puff(day: 0, hour: $0), RecoveryFixtures.puff(day: 1, hour: $0)]
            }
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 16)
        XCTAssertEqual(insight.riskWindow?.eventCount, 8)
        XCTAssertEqual(insight.confidence, .tentative, "strong ratio but |E| = 16 < 20 → tentative")
    }

    // MARK: - dataState ladder

    func testEmptyInputIsEmptyState() throws {
        let insight = RecoveryEngine.insight(puffs: [], cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight, .empty)
        XCTAssertEqual(insight.dataState, .empty)
        XCTAssertNil(insight.riskWindow)
        XCTAssertEqual(insight.confidence, .insufficient)
        XCTAssertEqual(insight.loggingConsistency, .unknown)
    }

    func testSparseByLowEventCount() throws {
        let puffs = RecoveryFixtures.dailyPuffs(count: 5, hour: 16, startDay: 0)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 20), calendar: cal)
        XCTAssertEqual(insight.dataState, .sparse, "|E| = 5 < 15 ⇒ sparse even with a long span")
        XCTAssertNil(insight.riskWindow)
    }

    func testSparseByShortSpan() throws {
        // 15 events but packed into an 11-day span → sparse via the span floor.
        let puffs = RecoveryFixtures.dailyPuffs(count: 11, hour: 16, startDay: 0)
            + RecoveryFixtures.burst(count: 4, day: 10, hour: 16)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 10), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 15)
        XCTAssertEqual(insight.evidence.observationSpanDays, 11)
        XCTAssertEqual(insight.dataState, .sparse, "span 11 < 14 ⇒ sparse despite |E| ≥ 15")
    }

    func testSufficientWhenBothFloorsMet() throws {
        let puffs = RecoveryFixtures.dailyPuffs(count: 12, hour: 16, startDay: 0)
            + RecoveryFixtures.dailyPuffs(count: 3, hour: 8, startDay: 0)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.dataState, .sufficient)
    }
}

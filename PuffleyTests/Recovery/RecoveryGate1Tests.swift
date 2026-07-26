import XCTest
@testable import Puffley

/// §2 Gate 1 (data sufficiency): `|E| ≥ 15`, `span ≥ 14`, and the top bucket's
/// `distinctDays ≥ 3`. Failing any one suppresses the window (`riskWindow == nil`,
/// `confidence == .insufficient`). Boundaries are exercised one at a time.
final class RecoveryGate1Tests: XCTestCase {

    private let cal = RecoveryFixtures.utc

    // MARK: - |E| boundary: 14 (fail) vs 15 (pass)

    func testFourteenEventsIsInsufficientFifteenPasses() throws {
        // Strong dominance held constant; only the event total crosses 15.
        // 11 top-bucket days + 3 runner = 14; add one more top day → 15.
        let runner = RecoveryFixtures.dailyPuffs(count: 3, hour: 8, startDay: 0)
        let now = RecoveryFixtures.now(day: 13) // earliest day 0 → span 14

        let fourteen = RecoveryFixtures.dailyPuffs(count: 11, hour: 16, startDay: 0) + runner
        let i14 = RecoveryEngine.insight(puffs: fourteen, cravings: [], now: now, calendar: cal)
        XCTAssertEqual(i14.evidence.totalEvents, 14)
        XCTAssertNil(i14.riskWindow, "|E| = 14 < 15 fails Gate 1")
        XCTAssertEqual(i14.confidence, .insufficient)

        let fifteen = RecoveryFixtures.dailyPuffs(count: 12, hour: 16, startDay: 0) + runner
        let i15 = RecoveryEngine.insight(puffs: fifteen, cravings: [], now: now, calendar: cal)
        XCTAssertEqual(i15.evidence.totalEvents, 15)
        XCTAssertNotNil(i15.riskWindow, "|E| = 15 clears the event floor")
        XCTAssertEqual(i15.riskWindow?.startHour, 16)
    }

    // MARK: - span boundary: 13 (fail) vs 14 (pass)

    func testThirteenDaySpanIsInsufficientFourteenPasses() throws {
        // Identical events (|E| = 15, dominant); only `now` moves the span.
        let puffs = RecoveryFixtures.dailyPuffs(count: 12, hour: 16, startDay: 0)
            + RecoveryFixtures.dailyPuffs(count: 3, hour: 8, startDay: 0)

        let span13 = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                            now: RecoveryFixtures.now(day: 12), calendar: cal)
        XCTAssertEqual(span13.evidence.observationSpanDays, 13)
        XCTAssertNil(span13.riskWindow, "span 13 < 14 fails Gate 1")
        XCTAssertEqual(span13.dataState, .sparse, "span < minSpanDays ⇒ sparse")

        let span14 = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                            now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(span14.evidence.observationSpanDays, 14)
        XCTAssertNotNil(span14.riskWindow, "span 14 clears the span floor")
        XCTAssertEqual(span14.dataState, .sufficient)
    }

    // MARK: - top-bucket distinctDays boundary: 2 (fail) vs 3 (pass)

    func testTopBucketNeedsThreeDistinctDays() throws {
        // A late runner event on day 13 fixes span 14; |E| = 15 in both cases.
        let runner = [RecoveryFixtures.puff(day: 13, hour: 8)]
        let now = RecoveryFixtures.now(day: 13)

        // Top bucket spread over only 2 days → fails the one-binge-day guard.
        let twoDays = RecoveryFixtures.burst(count: 7, day: 0, hour: 16)
            + RecoveryFixtures.burst(count: 7, day: 1, hour: 16) + runner
        let i2 = RecoveryEngine.insight(puffs: twoDays, cravings: [], now: now, calendar: cal)
        XCTAssertEqual(i2.evidence.totalEvents, 15)
        XCTAssertEqual(i2.dataState, .sufficient, "enough events and span — but concentrated in 2 days")
        XCTAssertNil(i2.riskWindow, "topDays = 2 < 3 fails Gate 1")

        // Same counts spread over 3 days → passes.
        let threeDays = RecoveryFixtures.burst(count: 5, day: 0, hour: 16)
            + RecoveryFixtures.burst(count: 5, day: 1, hour: 16)
            + RecoveryFixtures.burst(count: 4, day: 2, hour: 16) + runner
        let i3 = RecoveryEngine.insight(puffs: threeDays, cravings: [], now: now, calendar: cal)
        XCTAssertEqual(i3.evidence.totalEvents, 15)
        XCTAssertEqual(i3.riskWindow?.distinctDays, 3, "topDays = 3 clears the guard")
        XCTAssertEqual(i3.riskWindow?.startHour, 16)
    }
}

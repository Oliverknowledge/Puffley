import XCTest
@testable import Puffley

/// §3b — the logging-consistency guard. `density(half) = distinctLoggedDays /
/// calendarDays`; `.unstable` when the recent half falls below the floor (0.35)
/// or drops below half the earlier half's density; `.unknown` when the span is
/// too short to split; `.stable` otherwise. Crucially, `.unstable` suppresses the
/// preparedness comparison but NEVER the risk window.
final class RecoveryConsistencyTests: XCTestCase {

    private let cal = RecoveryFixtures.utc

    func testUnknownWhenSpanTooShortToSplit() throws {
        let puffs = RecoveryFixtures.dailyPuffs(count: 6, hour: 16, startDay: 0)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 5), calendar: cal)
        XCTAssertEqual(insight.evidence.observationSpanDays, 6)
        XCTAssertEqual(insight.loggingConsistency, .unknown, "span 6 < 14 can't be split into halves")
    }

    func testStableWhenLoggingIsEvenAcrossBothHalves() throws {
        // One event every day, days 0…13 → both halves at density 1.0.
        let puffs = RecoveryFixtures.dailyPuffs(count: 14, hour: 16, startDay: 0)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.loggingConsistency, .stable)
    }

    func testUnstableByRecentDensityBelowFloor() throws {
        // Earlier half fully logged (7/7 = 1.0); recent half only day 7 (1/7 ≈ 0.14).
        let puffs = RecoveryFixtures.dailyPuffs(count: 7, hour: 16, startDay: 0)
            + RecoveryFixtures.burst(count: 1, day: 7, hour: 16)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.evidence.observationSpanDays, 14)
        XCTAssertEqual(insight.loggingConsistency, .unstable, "recent density 0.14 < floor 0.35")
    }

    func testUnstableByDropRatioWhileAboveFloor() throws {
        // Earlier 1.0; recent 3/7 ≈ 0.43 — above the 0.35 floor but below 0.5·earlier.
        let puffs = RecoveryFixtures.dailyPuffs(count: 7, hour: 16, startDay: 0)
            + RecoveryFixtures.dailyPuffs(count: 3, hour: 16, startDay: 7)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.loggingConsistency, .unstable, "0.43 ≥ floor but < 0.5·1.0 → drop → unstable")
    }

    func testStableWhenRecentDensityStaysAboveHalf() throws {
        // Earlier 1.0; recent 4/7 ≈ 0.57 ≥ 0.5·earlier and ≥ floor → stable.
        let puffs = RecoveryFixtures.dailyPuffs(count: 7, hour: 16, startDay: 0)
            + RecoveryFixtures.dailyPuffs(count: 4, hour: 16, startDay: 7)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.loggingConsistency, .stable)
    }

    // MARK: - unstable suppresses the comparison but keeps the window (§3b)

    func testUnstableNilsComparisonButNotTheWindow() throws {
        // A genuine dominant window AND unstable logging AND enough paired cravings.
        let puffs = RecoveryFixtures.dailyPuffs(count: 7, hour: 16, startDay: 0) // earlier half fully logged
            + RecoveryFixtures.burst(count: 5, day: 7, hour: 16)                 // recent: only day 7
            + RecoveryFixtures.dailyPuffs(count: 7, hour: 8, startDay: 0)        // runner bucket
        // Comparison cravings sit on already-logged earlier days, in low buckets,
        // so they neither add recent logged-days nor overtake the top bucket.
        let prepared = (0..<5).map {
            RecoveryFixtures.craving(day: $0, hour: 20, outcome: $0 < 3 ? .resisted : .gaveIn, wasPrepared: true)
        }
        let unprepared = (0..<5).map {
            RecoveryFixtures.craving(day: $0, hour: 22, outcome: $0 < 2 ? .resisted : .gaveIn, wasPrepared: false)
        }
        let cravings = prepared + unprepared

        let insight = RecoveryEngine.insight(puffs: puffs, cravings: cravings,
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)

        XCTAssertEqual(insight.loggingConsistency, .unstable)
        XCTAssertNotNil(insight.riskWindow, "an observed cluster is a fact — unstable logging never hides it")
        XCTAssertEqual(insight.riskWindow?.startHour, 16)
        XCTAssertNil(insight.comparison, "unstable logging suppresses the preparedness comparison")

        // Prove it is the guard, not the sample size: preparedness() alone is non-nil.
        let raw = RecoveryEngine.preparedness(cravings: cravings, calendar: cal)
        XCTAssertNotNil(raw, "both arms clear the 5-sample floor; only the consistency guard nils it in the insight")
    }
}

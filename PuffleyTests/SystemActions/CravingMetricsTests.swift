import XCTest
@testable import Puffley

/// "Cravings delayed this week" derivation (contract §2). Pure over raw
/// `Craving` records with an injectable `Calendar`: the window is
/// `[startOfWeek(now), now]`, only `.resisted` counts, `minutesOfSpace` is the
/// elapsed delay capped at the chosen duration. `.gaveIn`/`nil` are excluded
/// (never framed as failure). Empty and sparse states, and exact boundaries.
final class CravingMetricsTests: XCTestCase {

    /// Deterministic calendar: fixed UTC, week starts Monday.
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2 // Monday
        return c
    }

    /// Wednesday 2023-11-15 12:00 UTC — comfortably mid-week.
    private var now: Date { Date(timeIntervalSince1970: 1_700_049_600) }

    private var weekStart: Date { calendar.dateInterval(of: .weekOfYear, for: now)!.start }

    private func craving(offsetFromWeekStart seconds: TimeInterval,
                         delayMinutes: Int = 5,
                         endedAfter: TimeInterval? = nil,
                         outcome: CravingOutcome?) -> Craving {
        let started = weekStart.addingTimeInterval(seconds)
        return Craving(timestamp: started, delayMinutes: delayMinutes, startedAt: started,
                       endedAt: endedAfter.map { started.addingTimeInterval($0) }, outcome: outcome)
    }

    // MARK: count — outcome filtering

    func testOnlyResistedCravingsAreCounted() throws {
        let cravings = [
            craving(offsetFromWeekStart: 3600, outcome: .resisted),
            craving(offsetFromWeekStart: 3600, outcome: .resisted),
            craving(offsetFromWeekStart: 3600, outcome: .gaveIn),  // excluded
            craving(offsetFromWeekStart: 3600, outcome: nil),      // excluded
        ]

        let metrics = CravingMetrics.thisWeek(cravings: cravings, now: now, calendar: calendar)

        XCTAssertEqual(metrics.cravingsDelayed, 2, "only .resisted count; .gaveIn and nil are excluded")
    }

    func testGaveInAndNilContributeNoMinutes() throws {
        let cravings = [
            craving(offsetFromWeekStart: 3600, delayMinutes: 10, outcome: .gaveIn),
            craving(offsetFromWeekStart: 3600, delayMinutes: 10, outcome: nil),
        ]

        let metrics = CravingMetrics.thisWeek(cravings: cravings, now: now, calendar: calendar)

        XCTAssertEqual(metrics, .empty, "excluded outcomes add neither count nor minutes")
    }

    // MARK: window bounds

    func testCravingBeforeThisWeekIsExcluded() throws {
        let lastWeek = craving(offsetFromWeekStart: -3600, outcome: .resisted) // 1h before week start
        let metrics = CravingMetrics.thisWeek(cravings: [lastWeek], now: now, calendar: calendar)
        XCTAssertEqual(metrics.cravingsDelayed, 0, "a craving before startOfWeek is out of window")
    }

    func testCravingAfterNowIsExcluded() throws {
        let future = Craving(timestamp: now.addingTimeInterval(3600), delayMinutes: 5,
                             startedAt: now.addingTimeInterval(3600), outcome: .resisted)
        let metrics = CravingMetrics.thisWeek(cravings: [future], now: now, calendar: calendar)
        XCTAssertEqual(metrics.cravingsDelayed, 0, "a craving after now is out of window")
    }

    func testBoundaryAtStartOfWeekIsInclusive() throws {
        let atStart = Craving(timestamp: weekStart, delayMinutes: 5, startedAt: weekStart, outcome: .resisted)
        let metrics = CravingMetrics.thisWeek(cravings: [atStart], now: now, calendar: calendar)
        XCTAssertEqual(metrics.cravingsDelayed, 1, "timestamp exactly at startOfWeek is included (>=)")
    }

    func testBoundaryAtNowIsInclusive() throws {
        let atNow = Craving(timestamp: now, delayMinutes: 5, startedAt: now, outcome: .resisted)
        let metrics = CravingMetrics.thisWeek(cravings: [atNow], now: now, calendar: calendar)
        XCTAssertEqual(metrics.cravingsDelayed, 1, "timestamp exactly at now is included (<=)")
    }

    // MARK: minutesOfSpace

    func testEndedCravingUsesElapsedCappedAtDuration() throws {
        // 250s elapsed on a 5-minute (300s) delay -> 4 whole minutes (floored).
        let c = craving(offsetFromWeekStart: 3600, delayMinutes: 5, endedAfter: 250, outcome: .resisted)
        let metrics = CravingMetrics.thisWeek(cravings: [c], now: now, calendar: calendar)
        XCTAssertEqual(metrics.minutesOfSpace, 4, "elapsed 250s floors to 4 minutes")
    }

    func testElapsedIsCappedAtTheChosenDuration() throws {
        // Ended long after the 2-minute cap -> capped at 2 minutes, never more.
        let c = craving(offsetFromWeekStart: 3600, delayMinutes: 2, endedAfter: 6000, outcome: .resisted)
        let metrics = CravingMetrics.thisWeek(cravings: [c], now: now, calendar: calendar)
        XCTAssertEqual(metrics.minutesOfSpace, 2, "elapsed is capped at delayMinutes")
    }

    func testUnendedCravingUsesTheFullDuration() throws {
        let c = craving(offsetFromWeekStart: 3600, delayMinutes: 10, endedAfter: nil, outcome: .resisted)
        let metrics = CravingMetrics.thisWeek(cravings: [c], now: now, calendar: calendar)
        XCTAssertEqual(metrics.minutesOfSpace, 10, "no endedAt -> the full chosen duration counts")
    }

    func testMinutesSumAcrossResistedCravings() throws {
        let cravings = [
            craving(offsetFromWeekStart: 3600, delayMinutes: 5, endedAfter: nil, outcome: .resisted), // 5
            craving(offsetFromWeekStart: 3600, delayMinutes: 10, endedAfter: 250, outcome: .resisted), // 4
            craving(offsetFromWeekStart: 3600, delayMinutes: 99, outcome: .gaveIn),                     // excluded
        ]
        let metrics = CravingMetrics.thisWeek(cravings: cravings, now: now, calendar: calendar)
        XCTAssertEqual(metrics.cravingsDelayed, 2)
        XCTAssertEqual(metrics.minutesOfSpace, 9, "5 + 4, excluded craving adds nothing")
    }

    // MARK: empty / sparse

    func testEmptyInputYieldsEmptyMetrics() throws {
        XCTAssertEqual(CravingMetrics.thisWeek(cravings: [], now: now, calendar: calendar), .empty)
    }

    func testSparseSingleResistedCraving() throws {
        let one = craving(offsetFromWeekStart: 7200, delayMinutes: 15, endedAfter: nil, outcome: .resisted)
        let metrics = CravingMetrics.thisWeek(cravings: [one], now: now, calendar: calendar)
        XCTAssertEqual(metrics, CravingWeekMetrics(cravingsDelayed: 1, minutesOfSpace: 15))
    }
}

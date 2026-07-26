import XCTest
@testable import Puffley

/// A fixed instant and a fixed-timezone calendar, so these tests are
/// deterministic regardless of the machine's local timezone. Mirrors the
/// convention in `PuffleyTests/Reflection/Domain/DailyTargetTests.swift`.
private let referenceDate = Date(timeIntervalSince1970: 1_704_110_400) // 2024-01-01 12:00:00 UTC

private func makeUTCCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private let calendar = makeUTCCalendar()

/// Anchors 13 days before `referenceDate` by default, so a default
/// `windowDays: 14` report never reaches before `plan.anchorDate` (which
/// would trip `resolveTarget`'s debug assertion).
private func makePlan(anchor: Double = 60, rate: Double = 0.10, floor: Int = 1,
                      anchorDaysAgo: Int = 13, now: Date = referenceDate) -> TaperPlan {
    let today = calendar.startOfDay(for: now)
    let anchorDate = calendar.date(byAdding: .day, value: -anchorDaysAgo, to: today)!
    return TaperPlan(anchorValue: anchor, anchorDate: anchorDate, weeklyReductionRate: rate, floorTarget: floor)
}

/// A `PuffEntry` timestamped mid-afternoon on `daysAgo` relative to `now`,
/// well clear of any midnight boundary unless a test deliberately wants one.
private func entry(daysAgo: Int, count: Int, estimate: Bool = false, now: Date = referenceDate,
                   calendar cal: Calendar = calendar) -> PuffEntry {
    let today = cal.startOfDay(for: now)
    let day = cal.date(byAdding: .day, value: -daysAgo, to: today)!
    return PuffEntry(timestamp: day.addingTimeInterval(14 * 3600), count: count, isEstimate: estimate)
}

final class ProgressAnalyticsTests: XCTestCase {

    // MARK: Regression — fresh onboarding (anchor == today) must not trap

    /// The release-blocking crash: right after onboarding, `anchorDate` is
    /// today, so the entire trailing 14-day window is BEFORE the anchor with no
    /// persisted records. Building Progress (which `RootTabView` does eagerly)
    /// walked those pre-anchor days through `resolveTarget`, whose debug
    /// `assert(day >= anchorDay)` trapped and killed the app. Every other test
    /// in this file deliberately anchors 13 days back to dodge that assertion
    /// (see the file header) — this one anchors TODAY on purpose. It would have
    /// crashed the whole debug test run before the fix.
    func testFreshAnchorReportDoesNotTrapAndUsesBaselineForPreAnchorDays() {
        let plan = makePlan(anchorDaysAgo: 0)   // anchor == today
        let report = ProgressAnalytics.report(entries: [], records: [], plan: plan,
                                              now: referenceDate, windowDays: 14, calendar: calendar)

        XCTAssertEqual(report.days.count, 14)
        XCTAssertTrue(report.days.allSatisfy { !$0.hasAnyEntries }, "a brand-new user has no logged days")
        // Pre-anchor days resolve to the clamped day-0 curve value (the baseline).
        let baseline = TaperCurve.curveTarget(on: plan.anchorDate, plan: plan, calendar: calendar)
        XCTAssertEqual(day(in: report, daysAgo: 10).target, baseline)
        XCTAssertEqual(day(in: report, daysAgo: 0).target, baseline)
    }

    /// The unit-level root cause: `resolveTarget` for a day before the anchor,
    /// with no record, returns the clamped baseline rather than trapping.
    func testResolveTargetBeforeAnchorReturnsClampedBaseline() {
        let plan = makePlan(anchorDaysAgo: 0)
        let preAnchor = calendar.date(byAdding: .day, value: -5, to: plan.anchorDate)!
        let resolved = TaperCurve.resolveTarget(on: preAnchor, plan: plan, records: [], calendar: calendar)
        XCTAssertEqual(resolved, TaperCurve.curveTarget(on: plan.anchorDate, plan: plan, calendar: calendar))
    }

    // MARK: Rule 1 — missing day is a gap, distinct from a logged zero

    func testMissingDayIsAGapDistinctFromLoggedZero() {
        let plan = makePlan()
        // offset 2: an explicit "logged zero" — a real entry recording no puffs.
        // offset 5: never logged at all — a gap.
        let entries = [entry(daysAgo: 2, count: 0)]
        let report = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate, calendar: calendar)

        let loggedZeroDay = day(in: report, daysAgo: 2)
        let gapDay = day(in: report, daysAgo: 5)

        XCTAssertTrue(loggedZeroDay.hasAnyEntries, "an explicit zero-count entry still counts as logged")
        XCTAssertEqual(loggedZeroDay.actual, 0)
        XCTAssertTrue(loggedZeroDay.isUnderTarget, "a real logged zero is legitimately under a positive target — unlike a gap")

        XCTAssertFalse(gapDay.hasAnyEntries, "a day with no entries at all is a gap")
        XCTAssertEqual(gapDay.actual, 0)
        XCTAssertFalse(gapDay.isUnderTarget, "a gap is never marked under-target, regardless of actual")
    }

    // MARK: Rule 2 — weekly totals exclude missing days, even across the week boundary

    func testWeeklyTotalsExcludeMissingDaysEvenAtTheWeekBoundary() {
        // 16-day window. This week's 7 logged days: offsets 0-6 (count 10 each).
        // A gap sits right at offset 7, exactly where a naive calendar-day
        // slice would draw the week boundary. Prior week's 7 logged days:
        // offsets 8-14 (count 6 each). Offset 15 is a trailing gap.
        var entries: [PuffEntry] = []
        for i in 0...6 { entries.append(entry(daysAgo: i, count: 10)) }
        for i in 8...14 { entries.append(entry(daysAgo: i, count: 6)) }

        let plan = makePlan(anchorDaysAgo: 15)
        let report = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate,
                                              windowDays: 16, calendar: calendar)

        XCTAssertFalse(day(in: report, daysAgo: 7).hasAnyEntries)
        XCTAssertFalse(day(in: report, daysAgo: 15).hasAnyEntries)

        // thisTotal = 7*10 = 70, priorTotal = 7*6 = 42 -> +66.7% -> rounds to 67.
        guard case .change(let percent, let isEstimate) = report.weeklyChange else {
            return XCTFail("expected .change, got \(report.weeklyChange)")
        }
        XCTAssertEqual(percent, 67)
        XCTAssertFalse(isEstimate)
    }

    // MARK: Rule 3 — noPriorData vs notEnoughHistory

    func testLastWeekTotalZeroYieldsNoPriorDataNeverAPercentage() {
        var entries: [PuffEntry] = []
        for i in 0...6 { entries.append(entry(daysAgo: i, count: 8)) }       // this week: logged, nonzero
        for i in 7...13 { entries.append(entry(daysAgo: i, count: 0)) }      // prior week: 7 logged zeros

        let plan = makePlan()
        let report = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate, calendar: calendar)

        switch report.weeklyChange {
        case .noPriorData:
            break // no associated percent to fabricate — the type itself guarantees this
        default:
            XCTFail("expected .noPriorData, got \(report.weeklyChange)")
        }
    }

    func testFewerThanSevenPriorLoggedDaysYieldsNotEnoughHistory() {
        var entries: [PuffEntry] = []
        for i in 0...6 { entries.append(entry(daysAgo: i, count: 8)) }   // this week: 7 logged
        for i in 7...12 { entries.append(entry(daysAgo: i, count: 5)) }  // prior: only 6 logged (offset 13 is a gap)

        let plan = makePlan()
        let report = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate, calendar: calendar)

        XCTAssertEqual(report.weeklyChange, .notEnoughHistory)
    }

    // MARK: Rule 4 — estimate honesty scoped to the relevant week(s)

    func testEstimateInEitherWeekMarksWeeklyChangeButBaselineOnlyCaresAboutThisWeek() {
        let plan = makePlan()

        // Estimate lands in the prior week only.
        var entries: [PuffEntry] = []
        entries.append(entry(daysAgo: 0, count: 8))
        for i in 1...6 { entries.append(entry(daysAgo: i, count: 8)) }
        entries.append(entry(daysAgo: 7, count: 5, estimate: true))
        for i in 8...13 { entries.append(entry(daysAgo: i, count: 5)) }

        let report = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate, calendar: calendar)

        guard case .change(_, let weeklyIsEstimate) = report.weeklyChange else {
            return XCTFail("expected .change, got \(report.weeklyChange)")
        }
        XCTAssertTrue(weeklyIsEstimate, "an estimate anywhere in either week taints the weekly-change percentage")
        XCTAssertFalse(report.baseline.isEstimate, "baseline only averages this week's logged days, which contains no estimate")
    }

    func testEstimateInThisWeekMarksBothWeeklyChangeAndBaseline() {
        let plan = makePlan()
        var entries: [PuffEntry] = []
        entries.append(entry(daysAgo: 0, count: 8, estimate: true))
        for i in 1...6 { entries.append(entry(daysAgo: i, count: 8)) }
        for i in 7...13 { entries.append(entry(daysAgo: i, count: 5)) }

        let report = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate, calendar: calendar)

        guard case .change(_, let weeklyIsEstimate) = report.weeklyChange else {
            return XCTFail("expected .change, got \(report.weeklyChange)")
        }
        XCTAssertTrue(weeklyIsEstimate)
        XCTAssertTrue(report.baseline.isEstimate)
    }

    // MARK: Rule 5 — historical targets preserved, no record mutated

    func testHistoricalTargetOverridePreservedAndStoreUnchangedAfterReport() throws {
        let plan = makePlan(anchor: 60, rate: 0.10, floor: 1)
        let store = InMemoryDailyTargetStore()
        let overrideDay = calendar.date(byAdding: .day, value: -3, to: calendar.startOfDay(for: referenceDate))!
        try store.upsert(DailyTargetRecord(date: overrideDay, value: 999, source: .reflectionOverride), calendar: calendar)

        let recordsBefore = try store.records()
        let report = ProgressAnalytics.report(entries: [], records: recordsBefore, plan: plan, now: referenceDate, calendar: calendar)
        let recordsAfter = try store.records()

        XCTAssertEqual(recordsBefore, recordsAfter, "report() must never mutate the source store/records")

        XCTAssertEqual(day(in: report, daysAgo: 3).target, 999, "a persisted override wins over the raw curve")
        let curveDay0 = TaperCurve.curveTarget(on: referenceDate, plan: plan, calendar: calendar)
        XCTAssertEqual(day(in: report, daysAgo: 0).target, curveDay0, "a day without a record falls back to the curve")
    }

    // MARK: Baseline comparison

    func testBaselineComparisonPercentBelowCorrect() {
        let plan = makePlan(anchor: 60)
        var entries: [PuffEntry] = []
        for i in 0...4 { entries.append(entry(daysAgo: i, count: 30)) } // 5 logged days this week, mean 30

        let report = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate, calendar: calendar)

        XCTAssertEqual(report.baseline.baseline, 60)
        XCTAssertEqual(report.baseline.recentAverage, 30)
        XCTAssertEqual(report.baseline.percentBelow, 50)
    }

    func testBaselineComparisonNilWhenNoLoggedDaysThisWeek() {
        let plan = makePlan(anchor: 60)
        let report = ProgressAnalytics.report(entries: [], records: [], plan: plan, now: referenceDate, calendar: calendar)

        XCTAssertNil(report.baseline.percentBelow)
        XCTAssertEqual(report.baseline.recentAverage, 0)
    }

    // MARK: Trend

    func testTrendImprovingWhenRecentHalfLowerThanEarlierHalf() {
        let plan = makePlan()
        // daysAgo (i) is distance from today, so small i = recent. Recent
        // days get the lower count, older days the higher one.
        let entries = (0..<8).map { entry(daysAgo: $0, count: 13 + $0) }

        let report = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate, calendar: calendar)
        XCTAssertEqual(report.trend, .improving)
    }

    func testTrendWorseningWhenRecentHalfHigherThanEarlierHalf() {
        let plan = makePlan()
        let entries = (0..<8).map { entry(daysAgo: $0, count: 20 + (7 - $0)) } // recent (small daysAgo) highest

        let report = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate, calendar: calendar)
        XCTAssertEqual(report.trend, .worsening)
    }

    func testTrendFlatWhenConstant() {
        let plan = makePlan()
        let entries = (0..<8).map { entry(daysAgo: $0, count: 12) }

        let report = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate, calendar: calendar)
        XCTAssertEqual(report.trend, .flat)
    }

    func testTrendInsufficientWithFewerThanFourLoggedDays() {
        let plan = makePlan()
        let entries = (0..<3).map { entry(daysAgo: $0, count: 12) }

        let report = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate, calendar: calendar)
        XCTAssertEqual(report.trend, .insufficient)
    }

    // MARK: Ordering and calendar/timezone injection

    func testDaysAreOrderedOldestToNewest() {
        let plan = makePlan()
        let report = ProgressAnalytics.report(entries: [], records: [], plan: plan, now: referenceDate, calendar: calendar)

        let dates = report.days.map { $0.date }
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertEqual(report.days.count, 14)
        XCTAssertEqual(report.days.last?.date, calendar.startOfDay(for: referenceDate))
    }

    func testCalendarInjectionChangesDayBoundaryForTheSameEntry() {
        // 2024-01-01 06:00 UTC. Under UTC this is Jan 1. Under US/Pacific
        // (UTC-8 in January, standard time) this is Dec 31, 22:00 local.
        let boundaryTimestamp = Date(timeIntervalSince1970: 1_704_088_800)
        let entries = [PuffEntry(timestamp: boundaryTimestamp, count: 4, isEstimate: false)]

        var pacific = Calendar(identifier: .gregorian)
        pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!

        let plan = makePlan(anchorDaysAgo: 13, now: referenceDate)

        let utcReport = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate,
                                                  windowDays: 14, calendar: calendar)
        let pacificReport = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate,
                                                      windowDays: 14, calendar: pacific)

        XCTAssertTrue(day(in: utcReport, daysAgo: 0).hasAnyEntries, "under UTC the entry lands on Jan 1 (today)")
        XCTAssertFalse(day(in: pacificReport, daysAgo: 0, usingCalendar: pacific).hasAnyEntries,
                       "under Pacific the same instant is Dec 31")
        XCTAssertTrue(day(in: pacificReport, daysAgo: 1, usingCalendar: pacific).hasAnyEntries,
                     "under Pacific the entry lands on the prior day")
    }

    // MARK: Empty window

    func testEmptyWindowHasEnoughForChartFalseAndSummaryIsTruthful() {
        let plan = makePlan()
        let report = ProgressAnalytics.report(entries: [], records: [], plan: plan, now: referenceDate, calendar: calendar)

        XCTAssertFalse(report.hasEnoughForChart)
        XCTAssertEqual(report.trend, .insufficient)
        XCTAssertEqual(report.weeklyChange, .notEnoughHistory)
        XCTAssertNil(report.baseline.percentBelow)
        XCTAssertFalse(report.accessibilitySummary.contains("%"), "no percentage may be fabricated with zero data")
        XCTAssertEqual(
            report.accessibilitySummary,
            "Not enough data yet to show a trend. Not enough history yet. No puffs logged in this window yet."
        )
    }

    // MARK: Large counts and sparse windows don't crash

    func testLargeCountsDoNotCrashOrProduceNonsensicalPercentages() {
        let plan = makePlan(anchor: 200)
        let entries = (0..<14).map { entry(daysAgo: $0, count: 100_000 + $0, estimate: true) }

        let report = ProgressAnalytics.report(entries: entries, records: [], plan: plan, now: referenceDate, calendar: calendar)

        XCTAssertEqual(report.days.count, 14)
        XCTAssertTrue(report.containsEstimates)
        if case .change = report.weeklyChange {} else { XCTFail("expected a computable change with 14 logged days") }
        XCTAssertNotNil(report.baseline.percentBelow)
    }

    func testSingleDayWindowDoesNotDivideByZero() {
        let plan = makePlan(anchorDaysAgo: 0)
        let emptyReport = ProgressAnalytics.report(entries: [], records: [], plan: plan, now: referenceDate,
                                                    windowDays: 1, calendar: calendar)
        XCTAssertEqual(emptyReport.days.count, 1)
        XCTAssertFalse(emptyReport.hasEnoughForChart)
        XCTAssertNil(emptyReport.baseline.percentBelow)

        let loggedReport = ProgressAnalytics.report(entries: [entry(daysAgo: 0, count: 3)], records: [], plan: plan,
                                                     now: referenceDate, windowDays: 1, calendar: calendar)
        XCTAssertEqual(loggedReport.days.count, 1)
        XCTAssertEqual(loggedReport.baseline.recentAverage, 3)
    }

    // MARK: Helpers

    /// `usingCalendar` defaults to the file-level UTC calendar; pass the
    /// same calendar a report was built with when that calendar differs
    /// (its day boundaries — and so its `ProgressDay.date` instants — do too).
    private func day(in report: ProgressReport, daysAgo: Int, usingCalendar cal: Calendar = calendar) -> ProgressDay {
        let target = cal.date(byAdding: .day, value: -daysAgo, to: cal.startOfDay(for: referenceDate))!
        guard let found = report.days.first(where: { $0.date == target }) else {
            XCTFail("no ProgressDay found for daysAgo=\(daysAgo)")
            return ProgressDay(id: target, date: target, hasAnyEntries: false, actual: 0, target: 0, containsEstimates: false)
        }
        return found
    }
}

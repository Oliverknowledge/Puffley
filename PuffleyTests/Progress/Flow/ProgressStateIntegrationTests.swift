import XCTest
@testable import Puffley

/// Integration coverage for `ProgressState` over real (in-memory) stores —
/// the layer `ProgressAnalyticsTests` (Agent B, `Domain/`) does not reach,
/// since those tests call `ProgressAnalytics.report` directly. This file
/// proves the same load-bearing rules hold once `ProgressState` is the thing
/// doing the store reads, the calendar/clock threading, and the caching
/// across `refresh()` — exactly the seam the orchestrator wired Today,
/// Reflection, and Progress together through
/// (`docs/phase-5-api-contract.md` "Agent B — State").
///
/// A fixed instant and a fixed-timezone calendar, mirroring
/// `ProgressAnalyticsTests`' convention, so these tests are deterministic
/// regardless of the machine's local timezone.
private let referenceDate = Date(timeIntervalSince1970: 1_704_110_400) // 2024-01-01 12:00:00 UTC

private func makeUTCCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private let calendar = makeUTCCalendar()

/// Anchors 13 days before `referenceDate` by default, so the default
/// 14-day window `ProgressState` computes never reaches before
/// `plan.anchorDate` (which would trip `resolveTarget`'s debug assertion).
private func makePlan(anchor: Double = 60, rate: Double = 0.10, floor: Int = 1,
                      anchorDaysAgo: Int = 13, now: Date = referenceDate) -> TaperPlan {
    let today = calendar.startOfDay(for: now)
    let anchorDate = calendar.date(byAdding: .day, value: -anchorDaysAgo, to: today)!
    return TaperPlan(anchorValue: anchor, anchorDate: anchorDate, weeklyReductionRate: rate, floorTarget: floor)
}

private func startOfDay(daysAgo: Int, now: Date = referenceDate, calendar cal: Calendar = calendar) -> Date {
    cal.date(byAdding: .day, value: -daysAgo, to: cal.startOfDay(for: now))!
}

/// A `PuffEntry` timestamped mid-afternoon on `daysAgo`, well clear of any
/// midnight boundary unless a test deliberately wants one.
private func entry(daysAgo: Int, count: Int, estimate: Bool = false, now: Date = referenceDate,
                   calendar cal: Calendar = calendar) -> PuffEntry {
    PuffEntry(timestamp: startOfDay(daysAgo: daysAgo, now: now, calendar: cal).addingTimeInterval(14 * 3600),
             count: count, isEstimate: estimate)
}

/// Builds a `ProgressState` over fresh in-memory stores, with `referenceDate`
/// and the file's UTC calendar injected via `clock`/`calendar` — the same
/// injection points `ProgressAnalyticsTests` uses on `ProgressAnalytics`
/// directly, threaded here through the constructor `ProgressState.preview`
/// does NOT expose (it hardcodes `Calendar.current`/`Date()` — see that
/// file's header comment). This is why these tests build `ProgressState`
/// with its designated initializer instead of `.preview`.
@MainActor
private func makeState(puffStore: PuffStore = InMemoryPuffStore(),
                       targetStore: DailyTargetStore = InMemoryDailyTargetStore(),
                       plan: TaperPlan, now: Date = referenceDate,
                       calendar cal: Calendar = calendar) -> ProgressState {
    ProgressState(puffStore: puffStore, targetStore: targetStore, plan: plan, clock: { now }, calendar: cal)
}

@MainActor
final class ProgressStateIntegrationTests: XCTestCase {

    // MARK: Rule 1 — gap vs logged-zero, end to end through ProgressState

    func testGapVsLoggedZeroThroughProgressStateOverAStore() throws {
        let plan = makePlan()
        let puffStore = InMemoryPuffStore()
        // offset 2: an explicit "logged zero" entry. offset 5 is never
        // touched at all -> a gap. Same distinction ProgressAnalyticsTests
        // makes at the pure-function layer; here it's proven end to end
        // through the store ProgressState actually reads.
        try puffStore.append(entry(daysAgo: 2, count: 0))
        let state = makeState(puffStore: puffStore, plan: plan)

        let loggedZeroDay = day(in: state.report, daysAgo: 2)
        let gapDay = day(in: state.report, daysAgo: 5)

        XCTAssertTrue(loggedZeroDay.hasAnyEntries, "an explicit zero-count entry still counts as logged")
        XCTAssertEqual(loggedZeroDay.actual, 0)
        XCTAssertTrue(loggedZeroDay.isUnderTarget, "a real logged zero is legitimately under a positive target")

        XCTAssertFalse(gapDay.hasAnyEntries, "a day ProgressState's store never recorded an entry for is a gap")
        XCTAssertFalse(gapDay.isUnderTarget, "a gap is never marked under-target")
    }

    // MARK: Rule 2 — weekly totals exclude a gap, demonstrated through the flip

    /// `ProgressState` fixes `windowDays` at the contract default (14), so
    /// unlike `ProgressAnalyticsTests`' 16-day-window test this can't show a
    /// gap being excluded from an otherwise-computable percentage (any gap
    /// in a 14-day window drops total logged days below the 14 both weeks
    /// need, so the result is always `.notEnoughHistory` — there's no room
    /// left for a gap to "not count towards" once one exists). What IS
    /// reachable, and is a real, distinct assertion on `ProgressState`: the
    /// SAME day, as a bare gap vs as an explicit logged-zero entry, flips
    /// the result from `.notEnoughHistory` to a computable `.change` — proof
    /// that only an actual entry (never mere absence) satisfies "a logged
    /// day" for the weekly totals.
    func testWeeklyChangeOnlyCountsAnExplicitlyLoggedDayNeverABareGap() throws {
        let plan = makePlan()

        let gapStore = InMemoryPuffStore()
        for i in 0...6 { try gapStore.append(entry(daysAgo: i, count: 10)) }   // this week: 7 logged
        for i in 7...12 { try gapStore.append(entry(daysAgo: i, count: 5)) }   // prior: 6 logged, offset 13 left a gap
        let gapState = makeState(puffStore: gapStore, plan: plan)
        XCTAssertEqual(gapState.report.weeklyChange, .notEnoughHistory,
                       "a bare gap at offset 13 leaves only 6 logged prior days — not enough history")

        let loggedZeroStore = InMemoryPuffStore()
        for i in 0...6 { try loggedZeroStore.append(entry(daysAgo: i, count: 10)) }
        for i in 7...12 { try loggedZeroStore.append(entry(daysAgo: i, count: 5)) }
        try loggedZeroStore.append(entry(daysAgo: 13, count: 0)) // same day, now an explicit logged zero
        let loggedZeroState = makeState(puffStore: loggedZeroStore, plan: plan)

        guard case .change(let percent, let isEstimate) = loggedZeroState.report.weeklyChange else {
            return XCTFail("expected .change once offset 13 is an explicit (even zero) entry, got \(loggedZeroState.report.weeklyChange)")
        }
        // thisTotal = 7*10 = 70, priorTotal = 6*5 + 0 = 30 -> +133.3% -> rounds to 133.
        XCTAssertEqual(percent, 133)
        XCTAssertFalse(isEstimate)
    }

    // MARK: Rule 3 — lastWeekTotal == 0 through ProgressState

    func testLastWeekTotalZeroYieldsNoPriorDataThroughProgressState() throws {
        let plan = makePlan()
        let puffStore = InMemoryPuffStore()
        for i in 0...6 { try puffStore.append(entry(daysAgo: i, count: 8)) }   // this week: logged, nonzero
        for i in 7...13 { try puffStore.append(entry(daysAgo: i, count: 0)) }  // prior week: 7 logged zeros
        let state = makeState(puffStore: puffStore, plan: plan)

        XCTAssertEqual(state.report.weeklyChange, .noPriorData)
    }

    // MARK: Rule 5 — historical targets preserved across refresh()

    func testHistoricalTargetOverridePreservedAndStoreUnchangedAcrossRefresh() throws {
        let plan = makePlan(anchor: 60, rate: 0.10, floor: 1)
        let targetStore = InMemoryDailyTargetStore()
        let overrideDay = startOfDay(daysAgo: 3)
        try targetStore.upsert(DailyTargetRecord(date: overrideDay, value: 999, source: .reflectionOverride), calendar: calendar)
        let recordsBefore = try targetStore.records()

        let state = makeState(targetStore: targetStore, plan: plan)
        XCTAssertEqual(day(in: state.report, daysAgo: 3).target, 999, "a persisted override wins over the raw curve")

        state.refresh()
        let recordsAfter = try targetStore.records()
        XCTAssertEqual(recordsBefore, recordsAfter, "ProgressState.refresh() must never mutate the target store's records")
        XCTAssertEqual(day(in: state.report, daysAgo: 3).target, 999, "the override survives refresh() unchanged")
    }

    // MARK: Estimate honesty and baseline comparison, through ProgressState

    func testEstimatedWeeklyChangeCarriesIsEstimateThroughProgressState() throws {
        let plan = makePlan()
        let puffStore = InMemoryPuffStore()
        try puffStore.append(entry(daysAgo: 0, count: 8, estimate: true))
        for i in 1...6 { try puffStore.append(entry(daysAgo: i, count: 8)) }
        for i in 7...13 { try puffStore.append(entry(daysAgo: i, count: 5)) }
        let state = makeState(puffStore: puffStore, plan: plan)

        guard case .change(_, let isEstimate) = state.report.weeklyChange else {
            return XCTFail("expected .change, got \(state.report.weeklyChange)")
        }
        XCTAssertTrue(isEstimate, "an estimated entry in the window taints the weekly-change percentage")
    }

    func testBaselineComparisonPercentBelowCorrectThroughProgressState() throws {
        let plan = makePlan(anchor: 60)
        let puffStore = InMemoryPuffStore()
        for i in 0...4 { try puffStore.append(entry(daysAgo: i, count: 30)) } // 5 logged days this week, mean 30
        let state = makeState(puffStore: puffStore, plan: plan)

        XCTAssertEqual(state.report.baseline.baseline, 60)
        XCTAssertEqual(state.report.baseline.recentAverage, 30)
        XCTAssertEqual(state.report.baseline.percentBelow, 50)
    }

    func testBaselineComparisonNilWhenNoLoggedDaysThisWeekThroughProgressState() {
        let plan = makePlan(anchor: 60)
        let state = makeState(plan: plan)

        XCTAssertNil(state.report.baseline.percentBelow)
        XCTAssertEqual(state.report.baseline.recentAverage, 0)
    }

    // MARK: Calendar/timezone injection actually reaches ProgressState

    /// `ProgressState.preview` hardcodes `Calendar.current` (that file's own
    /// comment on `compute`/`preview`), so it can't prove the injected
    /// calendar is honoured. The designated initializer takes a `calendar`
    /// parameter — this proves `ProgressState` actually threads it through
    /// to `ProgressAnalytics` rather than silently defaulting internally,
    /// which `ProgressAnalyticsTests`' equivalent test (on `Analytics`
    /// directly) cannot catch.
    func testCalendarInjectionChangesDayBoundaryThroughProgressState() throws {
        // 2024-01-01 06:00 UTC. Under UTC this is Jan 1. Under US/Pacific
        // (UTC-8 in January) this is Dec 31, 22:00 local.
        let boundaryTimestamp = Date(timeIntervalSince1970: 1_704_088_800)
        let puffStore = InMemoryPuffStore()
        try puffStore.append(PuffEntry(timestamp: boundaryTimestamp, count: 4, isEstimate: false))

        var pacific = Calendar(identifier: .gregorian)
        pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!

        let plan = makePlan(anchorDaysAgo: 13)

        let utcState = makeState(puffStore: puffStore, plan: plan, calendar: calendar)
        let pacificState = makeState(puffStore: puffStore, plan: plan, calendar: pacific)

        XCTAssertTrue(day(in: utcState.report, daysAgo: 0).hasAnyEntries, "under UTC the entry lands on Jan 1 (today)")
        XCTAssertFalse(day(in: pacificState.report, daysAgo: 0, usingCalendar: pacific).hasAnyEntries,
                       "under Pacific the same instant is Dec 31")
        XCTAssertTrue(day(in: pacificState.report, daysAgo: 1, usingCalendar: pacific).hasAnyEntries,
                     "under Pacific the entry lands on the prior day")
    }

    // MARK: Chart data ordering, through ProgressState

    func testDaysAreOrderedOldestToNewestThroughProgressState() {
        let plan = makePlan()
        let state = makeState(plan: plan)

        let dates = state.report.days.map { $0.date }
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertEqual(state.report.days.count, 14)
        XCTAssertEqual(state.report.days.last?.date, calendar.startOfDay(for: referenceDate))
    }

    // MARK: The Today -> Progress data path

    /// Logs to the SAME `PuffStore` `ProgressState` was built over — once
    /// before the state exists (mirrors opening Progress after already
    /// logging on Today) and once after, followed by `refresh()` (mirrors
    /// switching to Today, logging, then returning to an already-open
    /// Progress tab, which is exactly what `RootTabView`'s
    /// `.onAppear { progress.refresh() }` exists for).
    func testTodayToProgressLoopThroughTheSharedPuffStore() throws {
        let plan = makePlan()
        let puffStore = InMemoryPuffStore()
        try puffStore.append(entry(daysAgo: 0, count: 2))

        let state = makeState(puffStore: puffStore, plan: plan)
        XCTAssertEqual(day(in: state.report, daysAgo: 0).actual, 2,
                       "Progress built over a store that already has today's puffs reflects them immediately")

        try puffStore.append(PuffEntry(timestamp: referenceDate, count: 1, isEstimate: false))
        state.refresh()

        XCTAssertEqual(day(in: state.report, daysAgo: 0).actual, 3,
                       "a puff logged after Progress was built is picked up on refresh() — the Today->Progress data path")
    }

    // MARK: Helpers

    /// `usingCalendar` defaults to the file-level UTC calendar; pass the
    /// same calendar a state was built with when that calendar differs (its
    /// day boundaries — and so its `ProgressDay.date` instants — do too).
    private func day(in report: ProgressReport, daysAgo: Int, usingCalendar cal: Calendar = calendar) -> ProgressDay {
        let target = cal.date(byAdding: .day, value: -daysAgo, to: cal.startOfDay(for: referenceDate))!
        guard let found = report.days.first(where: { $0.date == target }) else {
            XCTFail("no ProgressDay found for daysAgo=\(daysAgo)")
            return ProgressDay(id: target, date: target, hasAnyEntries: false, actual: 0, target: 0, containsEstimates: false)
        }
        return found
    }
}

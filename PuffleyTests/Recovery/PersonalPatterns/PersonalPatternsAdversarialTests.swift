import XCTest
@testable import Puffley

/// Agent C — adversarial validation of `PersonalPatternsEngine` (personal-patterns
/// contract §4, §10, ownership §9). These tests TRY TO BREAK the honesty guarantees:
/// they probe both sides of every gate, feed sparse/empty/contradictory history, and
/// cross non-UTC + DST calendar boundaries so a silent off-by-one that fabricated a
/// day, or an over/under-claimed tier, would surface. Nothing reads `Date()`; every
/// instant is injected. Deterministic — an adversarial suite must never be flaky.
final class PersonalPatternsAdversarialTests: XCTestCase {

    private let cal = PPFixtures.utc
    private let cfg = PersonalPatternsConfig.default

    private func report(_ cravings: [Craving], now: Date, calendar: Calendar? = nil) -> PersonalPatternsReport {
        PersonalPatternsEngine.report(cravings: cravings, now: now, calendar: calendar ?? cal)
    }

    // MARK: - Sparse / empty history stays honest (P4)

    func testEmptyHistoryYieldsHonestDeterministicOverview() {
        let r = report([], now: PPFixtures.now(day: 10))
        XCTAssertTrue(r.findings.isEmpty)
        XCTAssertTrue(r.learning.isEmpty)
        XCTAssertNil(r.plansHonoured)
        // The fail-closed overview must state, honestly, that there is nothing yet —
        // never a fabricated insight and never pressure to log more.
        let overview = PersonalPatternsCopy.overview(r)
        XCTAssertTrue(overview.contains("not enough information yet"),
                      "empty report must read as 'not enough information yet': \"\(overview)\"")
        XCTAssertFalse(overview.lowercased().contains("pattern was"))
    }

    func testSingleAttributableAttemptIsLearningOnlyNoFinding() {
        // One resolved attributable moment → below minAttemptsEarly(3): no finding,
        // and a learning state that reports the honest remaining count (3 − 1 = 2).
        let c = [PPFixtures.craving(day: 0, trigger: .work, used: .delay(minutes: 5), outcome: .resisted)]
        let r = report(c, now: PPFixtures.now(day: 5))
        XCTAssertTrue(r.findings.isEmpty, "one attempt can never be a finding")
        let l = try! XCTUnwrap(r.learning.first { $0.id == "learning|work" })
        XCTAssertEqual(l.attemptsSoFar, 1)
        XCTAssertEqual(l.attemptsNeeded, 2, "3 − 1 = 2 more before an early observation")
        // And the overview falls to the learning line, not a claim.
        let overview = PersonalPatternsCopy.overview(r)
        XCTAssertTrue(overview.contains("2 more recorded moments"), "overview: \"\(overview)\"")
    }

    func testOnlyUnresolvedHistoryProducesNothing() {
        // A pile of unresolved (in-progress / dismissed) cravings must not manufacture
        // a finding, a learning state, or a span — they never enter rates.
        let c = (0..<9).map { PPFixtures.craving(day: $0, trigger: .work, used: .delay(minutes: 5), outcome: nil) }
        let r = report(c, now: PPFixtures.now(day: 12))
        XCTAssertTrue(r.findings.isEmpty)
        XCTAssertTrue(r.learning.isEmpty)
        XCTAssertNil(r.observationStart)
        XCTAssertEqual(r.distinctDays, 0)
    }

    // MARK: - Comparison boundaries (misleading-comparison prevention, §4)

    func testComparisonExactlyAtPerArmFloorIsShown() {
        // BOTH arms exactly at minComparisonSamplesPerArm(3) → the comparison appears.
        var cravings = (0..<3).map { PPFixtures.craving(day: $0, hour: 9, used: .hold, outcome: .resisted, wasPrepared: true) }
        cravings += (0..<3).map { PPFixtures.craving(day: $0, hour: 16, used: .hold, outcome: .gaveIn, wasPrepared: false) }
        let f = report(cravings, now: PPFixtures.now(day: 5)).findings.first { $0.kind == .preparedComparison }
        let c = try! XCTUnwrap(f?.comparison)
        XCTAssertEqual(c.aTotal, 3); XCTAssertEqual(c.bTotal, 3)
    }

    func testComparisonOneArmAtFloorMinusOneIsSuppressed() {
        // Prepared arm = 2 (floor − 1) → no comparison, no "better", nothing implied.
        var cravings = (0..<2).map { PPFixtures.craving(day: $0, hour: 9, used: .hold, outcome: .resisted, wasPrepared: true) }
        cravings += (0..<8).map { PPFixtures.craving(day: $0, hour: 16, used: .hold, outcome: .resisted, wasPrepared: false) }
        let f = report(cravings, now: PPFixtures.now(day: 9)).findings.first { $0.kind == .preparedComparison }
        XCTAssertNil(f, "a 2-sample arm can never anchor a comparison")
    }

    func testTiedComparisonCopyNeverRanksABetter() {
        // Prepared 3/5 (0.6), unprepared 4/6 (0.667): Δ ≈ 0.067 ≤ tieMargin → tied.
        // The sentence must say "similar" and must NEVER rank one arm above the other.
        var cravings = (0..<5).map { i in
            PPFixtures.craving(day: i, hour: 9, used: .hold, outcome: i < 3 ? .resisted : .gaveIn, wasPrepared: true)
        }
        cravings += (0..<6).map { i in
            PPFixtures.craving(day: i, hour: 16, used: .hold, outcome: i < 4 ? .resisted : .gaveIn, wasPrepared: false)
        }
        let f = try! XCTUnwrap(report(cravings, now: PPFixtures.now(day: 6)).findings.first { $0.kind == .preparedComparison })
        XCTAssertEqual(f.limitationReason, .tiedResults)
        let sentence = PersonalPatternsCopy.findingSentence(f).lowercased()
        XCTAssertTrue(sentence.contains("similar"), "tied comparison must read as 'similar': \(sentence)")
        for rank in ["better", "worse", "more effective", "less effective", "beats", "outperforms", "best"] {
            XCTAssertFalse(sentence.contains(rank), "tied comparison must never rank ('\(rank)'): \(sentence)")
        }
    }

    // MARK: - Seeded prepared/unprepared comparison tier is HONEST (flagged walkthrough item)

    #if DEBUG
    /// The seeded walkthrough shows the prepared/unprepared card as
    /// "Early observation · 20 moments across 13 days". 20/13 looks like it should be
    /// the higher tier — but the comparison tier gates on the WEAKER arm: it is
    /// `.moderate` only when BOTH arms ≥ minAttemptsModerate(6). The seeded prepared
    /// arm has just 5 resolved moments (dayOffsets 5…9), so `.early` is correct and
    /// conservative — the combined 20 is coverage across both arms, never the claim.
    /// This proves the flagged label is honest, not a mislabel.
    func testSeededComparisonIsEarlyBecausePreparedArmIsFive() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_720_000_000)
        let cravings = InMemoryCravingStore()
        DemoDataSeeder.seedIfRequested(onboarding: InMemoryOnboardingStore(),
                                       puffs: InMemoryPuffStore(),
                                       targets: InMemoryDailyTargetStore(),
                                       cravings: cravings, calendar: calendar, now: now)
        let r = PersonalPatternsEngine.report(cravings: (try? cravings.all()) ?? [], now: now, calendar: calendar)
        let comp = try! XCTUnwrap(r.findings.first { $0.kind == .preparedComparison },
                                  "the seeded persona must render a prepared-vs-unprepared comparison")
        XCTAssertEqual(comp.totalCount, 20, "combined coverage across both arms")
        XCTAssertEqual(comp.distinctDays, 13)
        let c = try! XCTUnwrap(comp.comparison)
        XCTAssertEqual(c.aTotal, 5, "prepared arm = 5 resolved moments")
        XCTAssertEqual(c.bTotal, 15)
        XCTAssertEqual(comp.confidence, .early,
                       "moderate needs BOTH arms ≥ 6; the prepared arm is 5, so .early is correct — not a mislabel")
        // And the chip that renders on the card is honestly worded from those counts.
        let chip = PersonalPatternsCopy.coverageChip(comp)
        XCTAssertEqual(chip, "Early observation · 20 moments across 13 days")
    }
    #endif

    // MARK: - Timezone: context bucketing follows the LOCAL wall clock

    func testTimeOfDayContextBucketsByLocalCalendar() {
        // Three no-trigger resolved moments at 16:00 UTC on distinct days. Under UTC
        // they fall in the 4–6 PM window; under +5:30 (DST-free) the SAME instants are
        // 21:30 local → the 8–10 PM window. The context label must follow the calendar.
        let cravings = (0..<3).map { PPFixtures.craving(day: $0, hour: 16, trigger: nil, used: .delay(minutes: 5), outcome: .resisted) }
        var ist = Calendar(identifier: .gregorian)
        ist.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)!  // +5:30, no DST

        let utcLabel = report(cravings, now: PPFixtures.now(day: 6)).findings.first?.contextLabel
        let istLabel = report(cravings, now: PPFixtures.now(day: 6), calendar: ist).findings.first?.contextLabel
        XCTAssertEqual(utcLabel, "4–6 PM", "16:00 UTC ⇒ 4–6 PM bucket under UTC")
        XCTAssertEqual(istLabel, "8–10 PM", "the SAME instants are 21:30 IST ⇒ 8–10 PM bucket")
    }

    // MARK: - DST: distinct-day counting must not fabricate or drop a day

    private func nyCalendar() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }
    private func nyDate(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h))!
    }
    private func nyCraving(_ date: Date) -> Craving {
        Craving(timestamp: date, delayMinutes: 5, startedAt: date, endedAt: nil,
                outcome: .resisted, wasPrepared: false, recommendedKind: nil,
                usedKind: .delay(minutes: 5), didEscalate: false,
                triggerCategory: .work, triggerSource: .claude, planFollowThrough: .notApplicable)
    }

    func testDSTFallBackDayCountsOnceInDistinctDays() {
        // 2023-11-05 is the 25-hour fall-back day. Three resolved work moments on
        // Nov 4/5/6 at 16:00 local must count as exactly 3 distinct days — the long
        // day must not split into two, nor collapse two days into one.
        let ny = nyCalendar()
        let cravings = [nyDate(2023, 11, 4, 16, calendar: ny),
                        nyDate(2023, 11, 5, 16, calendar: ny),
                        nyDate(2023, 11, 6, 16, calendar: ny)].map(nyCraving)
        let now = nyDate(2023, 11, 6, 20, calendar: ny)
        let f = try! XCTUnwrap(report(cravings, now: now, calendar: ny).findings.first { $0.kind == .contextIntervention })
        XCTAssertEqual(f.totalCount, 3)
        XCTAssertEqual(f.distinctDays, 3, "Nov 4/5/6 across the fall-back = 3 distinct days")
        XCTAssertEqual(f.confidence, .early)  // 3 attempts, 3 days
    }

    func testDSTSpringForwardNoCrashSaneDistinctDays() {
        // 2023-03-12 is the 23-hour spring-forward day. Moments on Mar 11/12/13 must
        // still be 3 distinct days — the missing hour must not fabricate or drop one.
        let ny = nyCalendar()
        let cravings = [nyDate(2023, 3, 11, 14, calendar: ny),
                        nyDate(2023, 3, 12, 14, calendar: ny),
                        nyDate(2023, 3, 13, 14, calendar: ny)].map(nyCraving)
        let now = nyDate(2023, 3, 13, 20, calendar: ny)
        let f = try! XCTUnwrap(report(cravings, now: now, calendar: ny).findings.first { $0.kind == .contextIntervention })
        XCTAssertEqual(f.distinctDays, 3, "Mar 11/12/13 across the spring-forward = 3 distinct days")
    }

    func testDSTRecencyWindowBoundaryIsHonest() {
        // The recency window (14 days) must be computed on the injected calendar. A
        // low-pass work context of 4 recent moments across the fall-back qualifies as
        // "harder lately"; the same moments moved outside the window must not.
        let ny = nyCalendar()
        let recent = [nyDate(2023, 11, 3, 16, calendar: ny), nyDate(2023, 11, 4, 16, calendar: ny),
                      nyDate(2023, 11, 5, 16, calendar: ny), nyDate(2023, 11, 6, 16, calendar: ny)].map { d -> Craving in
            Craving(timestamp: d, delayMinutes: 5, startedAt: d, endedAt: nil, outcome: .gaveIn,
                    wasPrepared: false, recommendedKind: nil, usedKind: nil, didEscalate: false,
                    triggerCategory: .work, triggerSource: .claude, planFollowThrough: .notApplicable)
        }
        // now inside the window → flagged.
        let hardest = report(recent, now: nyDate(2023, 11, 7, 12, calendar: ny), calendar: ny)
            .findings.first { $0.kind == .hardestContext }
        XCTAssertEqual(hardest?.totalCount, 4, "4 low-pass moments in-window ⇒ harder-lately context")
        XCTAssertEqual(hardest?.passedCount, 0)
        // now far past the window → the same moments fall out, nothing fabricated.
        let stale = report(recent, now: nyDate(2023, 12, 15, 12, calendar: ny), calendar: ny)
            .findings.first { $0.kind == .hardestContext }
        XCTAssertNil(stale, "moments older than the recency window must not be flagged")
    }

    // MARK: - Determinism across calendars

    func testDeterministicAcrossRepeatedCalls() {
        let ny = nyCalendar()
        let cravings = (4...9).map { nyDate(2023, 11, $0, 16, calendar: ny) }.map(nyCraving)
        let now = nyDate(2023, 11, 10, 12, calendar: ny)
        let first = report(cravings, now: now, calendar: ny)
        for _ in 0..<20 {
            XCTAssertEqual(report(cravings, now: now, calendar: ny), first)
        }
    }
}

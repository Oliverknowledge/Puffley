import XCTest
@testable import Puffley

/// Agent C — adversarial validation of the Recovery Engine (contract §12).
/// These tests TRY TO BREAK the engine at every frozen threshold, tie-break,
/// timezone/DST boundary, and honesty guard. They deliberately probe both sides
/// of every gate so a silent off-by-one or `>=`/`>` slip would surface. Nothing
/// here reads `Date()`; every date is injected through `RecoveryFixtures`.
final class RecoveryAdversarialTests: XCTestCase {

    private let cal = RecoveryFixtures.utc

    // MARK: - Local builders (bucket-precise, distinct-day aware)

    /// `count` events, all on the same `day` at `hour` (one bucket, one day).
    private func stack(_ count: Int, day: Int, hour: Int) -> [PuffEntry] {
        (0..<count).map { _ in RecoveryFixtures.puff(day: day, hour: hour) }
    }

    /// `count` events, one per day at `hour`, days `startDay ..< startDay+count`
    /// (one bucket, `count` distinct days).
    private func spread(_ count: Int, hour: Int, startDay: Int = 0) -> [PuffEntry] {
        RecoveryFixtures.dailyPuffs(count: count, hour: hour, startDay: startDay)
    }

    // MARK: - Gate 1: total-events boundary (14 vs 15)

    func testTotalEventsBoundary_14Fails_NoWindow() {
        // 9 @16h over 9 days (dominant, 9 distinct top-days) + 5 @8h → 14 events.
        // Dominance & span & top-days all satisfied; ONLY |E| is short.
        let puffs = spread(9, hour: 16) + spread(5, hour: 8)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 14)
        XCTAssertNil(insight.riskWindow, "|E|=14 < 15 fails Gate 1 → no window")
        XCTAssertEqual(insight.dataState, .sparse, "below minTotalEvents ⇒ sparse")
        XCTAssertEqual(insight.confidence, .insufficient)
    }

    func testTotalEventsBoundary_15Passes_Window() {
        // Same as above + one isolated 15th event in a fresh low bucket (does not
        // change c1=9 or c2=5): crosses |E| to exactly 15.
        let puffs = spread(9, hour: 16) + spread(5, hour: 8) + stack(1, day: 10, hour: 0)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 15)
        XCTAssertNotNil(insight.riskWindow, "|E|=15 meets Gate 1")
        XCTAssertEqual(insight.riskWindow?.startHour, 16)
        XCTAssertEqual(insight.dataState, .sufficient)
    }

    // MARK: - Gate 1: span boundary (13 vs 14 days)

    func testSpanBoundary_13DaysFails() {
        // 15 dominant events (latest event day 8); now on day 12 ⇒ span 13.
        let puffs = spread(9, hour: 16) + spread(6, hour: 8)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 12), calendar: cal)
        XCTAssertEqual(insight.evidence.observationSpanDays, 13)
        XCTAssertNil(insight.riskWindow, "span 13 < 14 fails Gate 1")
        XCTAssertEqual(insight.dataState, .sparse)
    }

    func testSpanBoundary_14DaysPasses() {
        let puffs = spread(9, hour: 16) + spread(6, hour: 8)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.evidence.observationSpanDays, 14)
        XCTAssertNotNil(insight.riskWindow, "span 14 meets Gate 1")
    }

    // MARK: - Gate 1: distinct-top-days binge guard (2 vs 3)

    func testTopBucketDistinctDays_2Fails_BingeGuard() {
        // 15 events in ONE bucket but only 2 distinct days (a 2-day binge) + a
        // tiny runner elsewhere for span. Massive dominance, yet Gate 1 rejects.
        let puffs = stack(8, day: 0, hour: 16) + stack(7, day: 1, hour: 16)
            + stack(1, day: 5, hour: 8) + stack(1, day: 6, hour: 8)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 17)
        XCTAssertEqual(insight.evidence.observationSpanDays, 14)
        XCTAssertNil(insight.riskWindow, "top bucket spans only 2 distinct days < 3 → binge guard fires")
    }

    func testTopBucketDistinctDays_3Passes() {
        let puffs = stack(5, day: 0, hour: 16) + stack(5, day: 1, hour: 16) + stack(5, day: 2, hour: 16)
            + stack(1, day: 5, hour: 8) + stack(1, day: 6, hour: 8)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.riskWindow?.distinctDays, 3, "top bucket now touches exactly 3 days")
        XCTAssertNotNil(insight.riskWindow)
        XCTAssertEqual(insight.riskWindow?.startHour, 16)
    }

    // MARK: - Gate 2: dominance ratio boundary (exactly 1.5)

    func testDominanceRatio_ExactlyMet_WithMargin_Window() {
        // c1=9, c2=6 ⇒ ratio 9 ≥ 1.5·6 = 9.0 (exact) AND margin 3 ≥ 3.
        let puffs = spread(9, hour: 16) + spread(6, hour: 8)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.riskWindow?.eventCount, 9)
        XCTAssertEqual(insight.riskWindow?.runnerUpCount, 6)
        XCTAssertNotNil(insight.riskWindow, "ratio exactly 1.5 AND margin exactly 3 → both pass")
    }

    func testDominanceRatio_JustBelow_NoWindow() {
        // c1=10, c2=7 ⇒ margin 3 ≥ 3 (passes) BUT ratio 10 ≥ 1.5·7 = 10.5 FAILS.
        // Isolates the ratio arm: sufficient margin must not rescue a thin ratio.
        let puffs = spread(10, hour: 16) + spread(7, hour: 8)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 17)
        XCTAssertNil(insight.riskWindow, "ratio 10 < 10.5 fails Gate 2 despite a 3-event margin")
    }

    // MARK: - Gate 2: dominance margin boundary (exactly 3)

    func testDominanceMargin_JustBelow_NoWindow() {
        // c1=6, c2=4 ⇒ ratio 6 ≥ 1.5·4 = 6.0 (passes) BUT margin 6−4 = 2 < 3 FAILS.
        // Fillers keep |E| ≥ 15 and span without creating a rival bucket.
        let puffs = spread(6, hour: 16) + spread(4, hour: 8)
            + stack(3, day: 9, hour: 0) + stack(2, day: 10, hour: 2)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 15)
        XCTAssertEqual(insight.dataState, .sufficient, "gates 1 satisfied — this is a pure Gate-2 rejection")
        XCTAssertNil(insight.riskWindow, "margin 2 < 3 fails Gate 2 despite ratio passing")
    }

    // MARK: - Confidence promotion edges (.tentative ↔ .established)

    func testEstablishedEdge_ExactlyMet() {
        // c1=10, c2=5 ⇒ c1 ≥ 2·c2 (exact) ; |E| padded to exactly 20.
        let puffs = spread(10, hour: 16) + spread(5, hour: 8)
            + stack(3, day: 9, hour: 0) + stack(2, day: 10, hour: 2)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 20)
        XCTAssertNotNil(insight.riskWindow)
        XCTAssertEqual(insight.confidence, .established,
                       "c1 = 2·c2 exactly AND |E| = 20 exactly ⇒ established")
    }

    func testEstablishedEdge_OneEventShort_IsTentative() {
        // Identical dominance but |E| = 19 (one filler removed) ⇒ tentative.
        let puffs = spread(10, hour: 16) + spread(5, hour: 8)
            + stack(3, day: 9, hour: 0) + stack(1, day: 10, hour: 2)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 19)
        XCTAssertNotNil(insight.riskWindow)
        XCTAssertEqual(insight.confidence, .tentative, "|E| = 19 < 20 blocks promotion")
    }

    func testEstablishedEdge_RatioOneShort_IsTentative() {
        // c1=9, c2=5 ⇒ 9 < 2·5 = 10 (ratio short) even though |E| ≥ 20.
        let puffs = spread(9, hour: 16) + spread(5, hour: 8)
            + stack(4, day: 9, hour: 0) + stack(2, day: 10, hour: 2)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 20)
        XCTAssertNotNil(insight.riskWindow)
        XCTAssertEqual(insight.confidence, .tentative, "c1 = 9 < 2·c2 = 10 blocks promotion")
    }

    // MARK: - Tied top buckets must deterministically suppress (no window)

    func testTiedTopBuckets_Suppressed() {
        // Two buckets both = 8 (16h and 8h), across enough days & span. A tie must
        // fail the ratio (c1 == c2) and produce NO window — deterministically.
        let puffs = spread(8, hour: 16) + spread(8, hour: 8)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(insight.evidence.totalEvents, 16)
        XCTAssertEqual(insight.dataState, .sufficient)
        XCTAssertNil(insight.riskWindow, "c1 == c2 fails ratio → tie suppressed")
    }

    func testTiedTopBuckets_DeterministicAcrossInputOrder() {
        // The tie result must not depend on which bucket was seen first.
        let a = spread(8, hour: 8) + spread(8, hour: 16)
        let b = spread(8, hour: 16) + spread(8, hour: 8)
        let ia = RecoveryEngine.insight(puffs: a, cravings: [], now: RecoveryFixtures.now(day: 13), calendar: cal)
        let ib = RecoveryEngine.insight(puffs: b, cravings: [], now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertEqual(ia, ib, "tie outcome is order-independent")
        XCTAssertNil(ia.riskWindow)
    }

    // MARK: - VERIFY: riskWindow is never non-nil when either gate fails (fuzz)

    func testInvariant_WindowImpliesBothGates_Fuzz() {
        var rng = SeededRNG(seed: 0xC0FFEE)
        for iteration in 0..<400 {
            var puffs: [PuffEntry] = []
            let n = Int.random(in: 0...40, using: &rng)
            for _ in 0..<n {
                let day = Int.random(in: 0...20, using: &rng)
                let hour = Int.random(in: 0...23, using: &rng)
                puffs.append(RecoveryFixtures.puff(day: day, hour: hour))
            }
            var cravings: [Craving] = []
            let m = Int.random(in: 0...10, using: &rng)
            for _ in 0..<m {
                let day = Int.random(in: 0...20, using: &rng)
                let hour = Int.random(in: 0...23, using: &rng)
                cravings.append(RecoveryFixtures.craving(day: day, hour: hour))
            }
            let insight = RecoveryEngine.insight(puffs: puffs, cravings: cravings,
                                                 now: RecoveryFixtures.now(day: 21), calendar: cal)
            guard let w = insight.riskWindow else { continue }
            // A named window MUST satisfy every gate simultaneously.
            XCTAssertGreaterThanOrEqual(insight.evidence.totalEvents, 15, "iter \(iteration): Gate1 |E|")
            XCTAssertGreaterThanOrEqual(insight.evidence.observationSpanDays, 14, "iter \(iteration): Gate1 span")
            XCTAssertGreaterThanOrEqual(w.distinctDays, 3, "iter \(iteration): Gate1 top-days")
            XCTAssertGreaterThanOrEqual(Double(w.eventCount), 1.5 * Double(w.runnerUpCount),
                                        "iter \(iteration): Gate2 ratio")
            XCTAssertGreaterThanOrEqual(w.eventCount - w.runnerUpCount, 3, "iter \(iteration): Gate2 margin")
            XCTAssertNotEqual(insight.confidence, .insufficient, "iter \(iteration): window ⇒ confidence set")
            XCTAssertEqual(insight.dataState, .sufficient, "iter \(iteration): window ⇒ sufficient")
        }
    }

    // MARK: - Determinism

    func testDeterministic_RepeatedCallsIdentical() {
        let puffs = spread(9, hour: 16) + spread(6, hour: 8)
        let cravings = (0..<6).map { RecoveryFixtures.craving(day: $0, hour: 20, outcome: .resisted, wasPrepared: $0 < 3) }
        let now = RecoveryFixtures.now(day: 13)
        let first = RecoveryEngine.insight(puffs: puffs, cravings: cravings, now: now, calendar: cal)
        for _ in 0..<25 {
            XCTAssertEqual(RecoveryEngine.insight(puffs: puffs, cravings: cravings, now: now, calendar: cal), first)
        }
    }

    func testDeterministic_InputOrderIndependent() {
        var rng = SeededRNG(seed: 0xABCDEF)
        let puffs = spread(9, hour: 16) + spread(6, hour: 8) + stack(2, day: 3, hour: 22)
        let shuffled = puffs.shuffled(using: &rng)
        let now = RecoveryFixtures.now(day: 13)
        XCTAssertEqual(RecoveryEngine.insight(puffs: puffs, cravings: [], now: now, calendar: cal),
                       RecoveryEngine.insight(puffs: shuffled, cravings: [], now: now, calendar: cal),
                       "insight must not depend on input ordering")
    }

    // MARK: - Sparse / empty / contradictory data stay calm & crash-free

    func testEmptyData_NoWindowNoCrash() {
        let insight = RecoveryEngine.insight(puffs: [], cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertNil(insight.riskWindow)
        XCTAssertEqual(insight.dataState, .empty)
        XCTAssertEqual(insight.confidence, .insufficient)
        XCTAssertEqual(insight.loggingConsistency, .unknown)
        XCTAssertEqual(insight.evidence.totalEvents, 0)
        XCTAssertEqual(insight.evidence.bucketCounts.reduce(0, +), 0, "no fabricated buckets")
    }

    func testEventsInFuture_RelativeToNow_NoCrashNoWindow() {
        // Contradictory data: every event is AFTER `now`. Must clamp span, stay
        // sparse, name no window, and never crash.
        let puffs = spread(20, hour: 16, startDay: 30) // days 30..49, now is day 13
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)
        XCTAssertGreaterThanOrEqual(insight.evidence.observationSpanDays, 1, "span clamped to ≥ 1")
        XCTAssertNil(insight.riskWindow, "future-only events cannot clear the span gate honestly")
    }

    func testSingleEvent_NoWindow() {
        let insight = RecoveryEngine.insight(puffs: stack(1, day: 0, hour: 16), cravings: [],
                                             now: RecoveryFixtures.now(day: 0), calendar: cal)
        XCTAssertNil(insight.riskWindow)
        XCTAssertEqual(insight.dataState, .sparse)
        XCTAssertEqual(insight.evidence.totalEvents, 1)
    }

    // MARK: - Preparedness: sample-floor & resolved-only (contract §6)

    func testPreparedness_ExactlyFivePerArm_NonNil() {
        let cravings = (0..<5).map { RecoveryFixtures.craving(day: $0, hour: 20, outcome: .resisted, wasPrepared: true) }
            + (0..<5).map { RecoveryFixtures.craving(day: $0 + 5, hour: 20, outcome: .gaveIn, wasPrepared: false) }
        let c = RecoveryEngine.preparedness(cravings: cravings, calendar: cal)
        XCTAssertNotNil(c, "5 per arm meets the floor")
        XCTAssertEqual(c?.preparedTotal, 5)
        XCTAssertEqual(c?.unpreparedTotal, 5)
        XCTAssertEqual(c?.preparedResisted, 5)
        XCTAssertEqual(c?.unpreparedResisted, 0)
    }

    func testPreparedness_FourInOneArm_IsNil() {
        let cravings = (0..<4).map { RecoveryFixtures.craving(day: $0, hour: 20, outcome: .resisted, wasPrepared: true) }
            + (0..<9).map { RecoveryFixtures.craving(day: $0 + 4, hour: 20, outcome: .resisted, wasPrepared: false) }
        XCTAssertNil(RecoveryEngine.preparedness(cravings: cravings, calendar: cal),
                     "prepared arm has only 4 resolved < 5 → nil")
    }

    func testPreparedness_OneArmEmpty_IsNil() {
        let allPrepared = (0..<8).map { RecoveryFixtures.craving(day: $0, hour: 20, outcome: .resisted, wasPrepared: true) }
        XCTAssertNil(RecoveryEngine.preparedness(cravings: allPrepared, calendar: cal),
                     "no unprepared samples → nil")
        let allUnprepared = (0..<8).map { RecoveryFixtures.craving(day: $0, hour: 20, outcome: .resisted, wasPrepared: false) }
        XCTAssertNil(RecoveryEngine.preparedness(cravings: allUnprepared, calendar: cal),
                     "no prepared samples → nil")
    }

    func testPreparedness_CountsOnlyResolvedCravings() {
        // 5 resolved + 3 unresolved per arm — totals must reflect ONLY the resolved.
        let cravings =
            (0..<5).map { RecoveryFixtures.craving(day: $0, hour: 20, outcome: .resisted, wasPrepared: true) } +
            (0..<3).map { RecoveryFixtures.craving(day: $0 + 5, hour: 21, outcome: nil, wasPrepared: true) } +
            (0..<5).map { RecoveryFixtures.craving(day: $0, hour: 22, outcome: .gaveIn, wasPrepared: false) } +
            (0..<3).map { RecoveryFixtures.craving(day: $0 + 5, hour: 23, outcome: nil, wasPrepared: false) }
        let c = RecoveryEngine.preparedness(cravings: cravings, calendar: cal)
        XCTAssertEqual(c?.preparedTotal, 5, "unresolved prepared cravings excluded")
        XCTAssertEqual(c?.unpreparedTotal, 5, "unresolved unprepared cravings excluded")
    }

    func testPreparedness_UnresolvedOnlyArm_IsNil() {
        // Prepared arm has 4 resolved + many unresolved; unresolved must not pad it.
        let cravings =
            (0..<4).map { RecoveryFixtures.craving(day: $0, hour: 20, outcome: .resisted, wasPrepared: true) } +
            (0..<10).map { RecoveryFixtures.craving(day: $0 + 4, hour: 21, outcome: nil, wasPrepared: true) } +
            (0..<6).map { RecoveryFixtures.craving(day: $0, hour: 22, outcome: .resisted, wasPrepared: false) }
        XCTAssertNil(RecoveryEngine.preparedness(cravings: cravings, calendar: cal),
                     "unresolved cravings cannot lift the prepared arm above the floor")
    }

    // MARK: - Logging-consistency guard: unstable nils comparison, keeps window,
    //         no improvement copy (contract §3b)

    func testUnstableLogging_KeepsWindow_NilsComparison_CleanCopy() {
        // Earlier half fully logged; recent half collapses to a single day → unstable.
        // A genuine dominant window still stands, and enough paired cravings exist.
        let puffs = spread(7, hour: 16, startDay: 0)            // earlier half top bucket, 7 days
            + stack(6, day: 7, hour: 16)                        // recent: all on day 7 only
            + spread(4, hour: 8, startDay: 0)                   // runner bucket
        let prepared = (0..<5).map {
            RecoveryFixtures.craving(day: $0, hour: 20, outcome: $0 < 3 ? .resisted : .gaveIn, wasPrepared: true)
        }
        let unprepared = (0..<5).map {
            RecoveryFixtures.craving(day: $0, hour: 22, outcome: $0 < 2 ? .resisted : .gaveIn, wasPrepared: false)
        }
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: prepared + unprepared,
                                             now: RecoveryFixtures.now(day: 13), calendar: cal)

        XCTAssertEqual(insight.loggingConsistency, .unstable)
        XCTAssertNotNil(insight.riskWindow, "an observed cluster is a fact — unstable never hides it")
        XCTAssertNil(insight.comparison, "unstable logging suppresses the comparison")
        // The raw comparison IS available — proving it is the guard, not sample size.
        XCTAssertNotNil(RecoveryEngine.preparedness(cravings: prepared + unprepared, calendar: cal))

        // Encouraging framing must fall back to factual (no consistency lead-in),
        // and no mode may emit improvement/causal language.
        let denylist = RecoveryDenylist.terms
        for mode in PresentationMode.allCases {
            let strings = [
                RecoveryCopy.headline(insight, mode: mode),
                RecoveryCopy.evidenceLine(insight, mode: mode),
                RecoveryCopy.learningState(insight, mode: mode),
                RecoveryCopy.accessibilitySummary(insight, mode: mode),
                RecoveryCopy.comparisonLine(insight.comparison),
            ]
            for s in strings {
                let lower = s.lowercased()
                for banned in denylist {
                    XCTAssertFalse(lower.contains(banned), "unstable copy leaked '\(banned)' in \(mode): \(s)")
                }
            }
        }
        // Encouraging must NOT prepend the "logging consistently" lead-in here.
        XCTAssertFalse(RecoveryCopy.headline(insight, mode: .encouraging).lowercased().contains("consistently"),
                       "encouraging framing is forbidden while logging is unstable")
    }

    // MARK: - Timezone: identical instants bucket by LOCAL wall-clock hour

    func testTimezoneShiftsBucketing_SameInstantsDifferentCalendars() {
        // 15 identical UTC instants at 16:00. Under UTC they land in bucket 8
        // (16–18); under a fixed +5:30 zone (no DST) they land in bucket 10 (21:30).
        let puffs = spread(15, hour: 16, startDay: 0)
        var kolkata = Calendar(identifier: .gregorian)
        kolkata.timeZone = TimeZone(secondsFromGMT: 5 * 3600 + 1800)! // +5:30, DST-free
        let now = RecoveryFixtures.now(day: 20)

        let utc = RecoveryEngine.insight(puffs: puffs, cravings: [], now: now, calendar: cal)
        let ist = RecoveryEngine.insight(puffs: puffs, cravings: [], now: now, calendar: kolkata)

        let utcTop = utc.evidence.bucketCounts.firstIndex(of: utc.evidence.bucketCounts.max()!)
        let istTop = ist.evidence.bucketCounts.firstIndex(of: ist.evidence.bucketCounts.max()!)
        XCTAssertEqual(utcTop, 8, "16:00 UTC ⇒ bucket 8 under UTC")
        XCTAssertEqual(istTop, 10, "16:00 UTC ⇒ 21:30 IST ⇒ bucket 10")
        XCTAssertNotEqual(utcTop, istTop, "the SAME instants bucket differently by local wall-clock")
    }

    // MARK: - DST: fall-back & spring-forward must not crash or misbucket

    private func nyCalendar() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    func testDST_FallBack_RepeatedLocalHourBucketsToLocalWallClock() {
        // 2023-11-05: clocks fall back 2:00 EDT → 1:00 EST, so 01:xx occurs twice.
        // 05:30 UTC = 01:30 EDT (hour 1); 06:30 UTC = 01:30 EST (hour 1). Both must
        // bucket to index 0 by the experienced wall-clock hour, with no crash.
        let ny = nyCalendar()
        let firstOneThirty = Date(timeIntervalSince1970: 1_699_162_200)  // 2023-11-05 05:30:00 UTC
        let secondOneThirty = Date(timeIntervalSince1970: 1_699_165_800) // 2023-11-05 06:30:00 UTC
        XCTAssertEqual(ny.component(.hour, from: firstOneThirty), 1)
        XCTAssertEqual(ny.component(.hour, from: secondOneThirty), 1)

        let puffs = [PuffEntry(timestamp: firstOneThirty, count: 1, isEstimate: false),
                     PuffEntry(timestamp: secondOneThirty, count: 1, isEstimate: false)]
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: Date(timeIntervalSince1970: 1_699_900_000), calendar: ny)
        XCTAssertEqual(insight.evidence.bucketCounts[0], 2, "both 1:30 AM occurrences bucket to index 0")
        XCTAssertNil(insight.riskWindow, "two events can't clear the gates — but must not crash")
    }

    func testDST_SpringForward_NoCrash_SaneSpan() {
        // 2023-03-12: 2:00 EST springs to 3:00 EDT (a 23-hour day). Events spanning
        // the transition must produce a sane span and never crash.
        let ny = nyCalendar()
        func nyDate(_ y: Int, _ mo: Int, _ d: Int, _ h: Int) -> Date {
            ny.date(from: DateComponents(year: y, month: mo, day: d, hour: h))!
        }
        var puffs: [PuffEntry] = []
        for day in 10...24 { // spans the March 12 spring-forward
            puffs.append(PuffEntry(timestamp: nyDate(2023, 3, day, 14), count: 1, isEstimate: false))
        }
        let now = nyDate(2023, 3, 25, 12)
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [], now: now, calendar: ny)
        XCTAssertEqual(insight.evidence.totalEvents, 15)
        XCTAssertEqual(insight.evidence.observationSpanDays, 16, "Mar 10…Mar 25 inclusive = 16 days (DST day counts once)")
        XCTAssertEqual(insight.riskWindow?.startHour, 14, "all events at local 14:00 ⇒ window 14–16")
    }

    func testDST_FallBack_DaySpanCountsOnce() {
        // A 25-hour fall-back day must still count as a single calendar day.
        let ny = nyCalendar()
        func nyDate(_ y: Int, _ mo: Int, _ d: Int, _ h: Int) -> Date {
            ny.date(from: DateComponents(year: y, month: mo, day: d, hour: h))!
        }
        let puffs = [PuffEntry(timestamp: nyDate(2023, 11, 4, 12), count: 1, isEstimate: false),
                     PuffEntry(timestamp: nyDate(2023, 11, 5, 12), count: 1, isEstimate: false),
                     PuffEntry(timestamp: nyDate(2023, 11, 6, 12), count: 1, isEstimate: false)]
        let insight = RecoveryEngine.insight(puffs: puffs, cravings: [],
                                             now: nyDate(2023, 11, 6, 18), calendar: ny)
        XCTAssertEqual(insight.evidence.observationSpanDays, 3, "Nov 4…6 inclusive = 3 days across the fall-back")
    }
}

/// Shared denylist of causal / improvement / trend language that copy must never
/// emit in any mode (contract §3b, §12). Superset of the orchestrator's own list.
enum RecoveryDenylist {
    static let terms = [
        "disappeared", "went down", "went up", "improved", "improve", "beat", "cured",
        "no longer", "graduated", "because", "thanks to", "works", "prevents", "stopped you",
        "trend", "decreased", "reduced", "increased", "fixed", "better", "worse", "progress",
    ]
}

/// Deterministic PRNG (SplitMix64) so every fuzz run is reproducible — an
/// adversarial suite must never itself be flaky.
struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

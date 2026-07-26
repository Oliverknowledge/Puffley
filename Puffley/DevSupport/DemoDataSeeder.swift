#if DEBUG
import Foundation

/// Seeds a realistic 14-day taper history into the real stores so the app
/// demos well offline (Risk 10, plan Step 8). Behind the `-seedDemoData`
/// launch arg — DEBUG-only, excluded from Release entirely.
///
///     xcrun simctl launch <dev> com.puffley.Puffley -seedDemoData
///
/// Deterministic: a fixed pseudo-random stream makes the seeded history
/// identical on every fresh install, so the demo is reproducible. Idempotent
/// per install — it no-ops once onboarding is complete (a real user, or an
/// already-seeded demo), so relaunching with the flag shows the SAME persisted
/// data rather than duplicating it. To re-seed, delete and reinstall the app.
enum DemoDataSeeder {

    /// Baseline 60/day, Steady pace (0.10/week), floor 5 — the plan's defaults.
    ///
    /// Today is deliberately seeded at a QUARTER of its target rather than half, so the
    /// Today load cloud opens at its lightest stage and a few `+5` taps walk the whole
    /// six-stage ramp. See the `dayIndex == 13` branch below.
    static func seedIfRequested(onboarding: OnboardingStore, puffs: PuffStore,
                                targets: DailyTargetStore, cravings: CravingStore,
                                calendar: Calendar = .current, now: Date = Date()) {
        // Only seed a fresh install; never overwrite a real or already-seeded user.
        guard (try? onboarding.loadIsComplete()) == false else { return }

        let today = calendar.startOfDay(for: now)
        guard let anchor = calendar.date(byAdding: .day, value: -13, to: today) else { return }

        let plan = TaperPlan(anchorValue: 60, anchorDate: anchor,
                             weeklyReductionRate: TaperPace.steady.weeklyReductionRate, floorTarget: 5)
        try? onboarding.save(plan: plan, baseline: 60, pace: .steady)
        try? onboarding.markComplete()

        var rng = SeededRNG(seed: 0x9E3779B97F4A7C15)

        for dayIndex in 0...13 {
            guard let date = calendar.date(byAdding: .day, value: dayIndex, to: anchor) else { continue }
            let target = TaperCurve.curveTarget(on: date, plan: plan, calendar: calendar)
            try? targets.upsert(DailyTargetRecord(date: date, value: target, source: .curveMaterialised),
                                calendar: calendar)

            // Actual count: mostly at or just under target (a taper going well),
            // with the odd day slightly over; today (the last day) is partial.
            let actual: Int
            if dayIndex == 13 {
                // Today starts LOW on purpose, so the load cloud has somewhere to go.
                //
                // At half the day's target the cloud already opens at `gathering`, and a
                // demo that taps `+5` a few times only ever sees two of the six stages.
                // Twelve is a quarter of today's ~49, which is the lowest stage that
                // still reads as a real morning's use — and tapping up from there walks
                // every stage the ramp has: light → gathering → heavy → laden → full.
                //
                // A fraction rather than a literal, so this holds if the baseline or the
                // pace ever changes and today's target moves with them.
                actual = max(1, Int((Double(target) * 0.25).rounded()))
            } else {
                let jitter = rng.int(inRange: -2...1)        // usually under, sometimes at
                let occasionalOver = rng.double() < 0.20 ? 2 : 0
                actual = max(0, target + jitter + occasionalOver)
            }

            seedPuffs(count: actual, on: date, dayIndex: dayIndex,
                      calendar: calendar, puffs: puffs, rng: &rng)
        }

        seedCravings(anchor: anchor, calendar: calendar, cravings: cravings)
    }

    /// The seeded "hard window" (16:00–17:59 → "4–6 PM"). Roughly half of each
    /// day's *logging moments* fall here, so one 2-hour bucket genuinely
    /// dominates and the RecoveryEngine's "most-recorded window" claim is true of
    /// the seeded data — not staged.
    private static let hardWindow = 16...17

    /// Logs a realistic handful of *entries* (logging moments) per day whose
    /// counts sum to the day's total — people log in batches, not once per puff.
    /// This keeps the window's EVENT count believable (tens across the fortnight,
    /// not hundreds) while the charted daily total stays exact. Up to two entries
    /// are exact "+1" taps (filled points); the rest are estimated batches
    /// (hollow points) — a genuine mix. ~half the entries land in `hardWindow`.
    private static func seedPuffs(count: Int, on date: Date, dayIndex: Int,
                                  calendar: Calendar, puffs: PuffStore, rng: inout SeededRNG) {
        guard count > 0 else { return }

        let windowEntries = 2 + rng.int(inRange: 0...1)     // 2–3 in-window moments
        let otherEntries = 2 + rng.int(inRange: 0...1)      // 2–3 elsewhere
        let slots = windowEntries + otherEntries
        let exactSingles = min(2, max(0, count - 1))        // a couple of exact taps
        let batchSlots = max(1, slots - exactSingles)
        let batches = splitCount(max(0, count - exactSingles), into: batchSlots)

        var entries: [(count: Int, isEstimate: Bool, inWindow: Bool)] = []
        for (i, c) in batches.enumerated() where c > 0 {
            entries.append((c, c > 1, i < windowEntries))
        }
        for k in 0..<exactSingles {
            entries.append((1, false, k == 0 && windowEntries > 0))  // one exact tap in-window
        }

        for entry in entries {
            let hour = entry.inWindow ? rng.int(inRange: hardWindow) : rng.int(inRange: 8...22)
            let minute = rng.int(inRange: 0...59)
            let stamp = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date
            try? puffs.append(PuffEntry(timestamp: stamp, count: entry.count, isEstimate: entry.isEstimate))
        }
    }

    /// Splits `total` (≥0) into `slots` positive-or-zero integer parts as evenly
    /// as possible. Deterministic — the demo stays reproducible.
    private static func splitCount(_ total: Int, into slots: Int) -> [Int] {
        let s = max(1, slots)
        let base = total / s
        let extra = total % s
        return (0..<s).map { base + ($0 < extra ? 1 : 0) }
    }

    /// Cravings across the fortnight, split into unprepared (manual "I'm having a
    /// craving") and prepared (started from a consented pre-arm at the hard
    /// window). Both arms clear the comparison's per-arm sample floor (5), so the
    /// recovery demo can render the *descriptive* prepared-vs-unprepared rates —
    /// prepared windows happen to show a higher pass rate here, stated as an
    /// observation, never as a causal claim. Most sit in the hard window, so they
    /// reinforce the same dominant risk window the puffs describe.
    /// The seeded craving history, designed so the deterministic
    /// `PersonalPatternsEngine` TRUTHFULLY produces (no hardcoded UI):
    /// - **work · a 5-minute pause** → a *moderate* finding (9 recorded moments,
    ///   6 passed, across 9 days);
    /// - **social · stepping away (a walk)** → an *early* finding (5 moments, 4 passed);
    /// - **moments with a drink · a 5-minute pause** → an *early* finding AND the
    ///   "harder lately" context (4 moments, 1 passed → a low in-window pass rate);
    /// - **boredom · holding** → an *insufficient/cold-start* state (only 2 moments);
    /// - prepared vs unprepared arms both qualify (a "looked similar" comparison);
    /// - plans-honoured: 4 of 5 prepared moments followed (1 partly) — including one
    ///   moment that was *followed and still vaped*, so the P5 separation is real.
    private static func seedCravings(anchor: Date, calendar: Calendar, cravings: CravingStore) {
        typealias Row = (dayOffset: Int, hour: Int, trigger: CravingTrigger, used: InterventionKind,
                         outcome: CravingOutcome?, prepared: Bool, plan: PlanFollowThrough)
        let plan: [Row] = [
            // work · delay:5 — 9 moments / 6 passed / 9 distinct days → moderate.
            (1, 16, .work, .delay(minutes: 5), .resisted, false, .notApplicable),
            (2, 17, .work, .delay(minutes: 5), .gaveIn,   false, .notApplicable),
            (3, 16, .work, .delay(minutes: 5), .resisted, false, .notApplicable),
            (4, 17, .work, .delay(minutes: 5), .resisted, false, .notApplicable),
            (5, 16, .work, .delay(minutes: 5), .resisted, true,  .followed),
            (6, 17, .work, .delay(minutes: 5), .resisted, true,  .followed),
            (7, 16, .work, .delay(minutes: 5), .gaveIn,   true,  .followed),   // followed, still vaped (P5)
            (8, 17, .work, .delay(minutes: 5), .resisted, true,  .followed),
            (9, 16, .work, .delay(minutes: 5), .gaveIn,   true,  .partial),
            // social · tiny:walk — 5 moments / 4 passed → early.
            (4, 20, .social, .tinyAction(id: "walk"), .resisted, false, .notApplicable),
            (7, 20, .social, .tinyAction(id: "walk"), .resisted, false, .notApplicable),
            (10, 20, .social, .tinyAction(id: "walk"), .resisted, false, .notApplicable),
            (12, 20, .social, .tinyAction(id: "walk"), .gaveIn,   false, .notApplicable),
            (13, 20, .social, .tinyAction(id: "walk"), .resisted, false, .notApplicable),
            // alcohol · delay:5 — 4 moments / 1 passed → early + "harder lately".
            (5, 22, .alcohol, .delay(minutes: 5), .gaveIn,   false, .notApplicable),
            (8, 22, .alcohol, .delay(minutes: 5), .gaveIn,   false, .notApplicable),
            (11, 22, .alcohol, .delay(minutes: 5), .resisted, false, .notApplicable),
            (12, 22, .alcohol, .delay(minutes: 5), .gaveIn,   false, .notApplicable),
            // boredom · hold — only 2 moments → cold-start / insufficient.
            (6, 14, .boredom, .hold, .resisted, false, .notApplicable),
            (13, 14, .boredom, .hold, .gaveIn,   false, .notApplicable),
            // in-progress today (no outcome yet).
            (13, 9, .work, .delay(minutes: 15), nil, false, .notApplicable),
        ]
        for r in plan {
            guard let day = calendar.date(byAdding: .day, value: r.dayOffset, to: anchor),
                  let started = calendar.date(bySettingHour: r.hour, minute: 0, second: 0, of: day) else { continue }
            let minutes: Int = { if case .delay(let m) = r.used { return m } else { return 5 } }()
            let ended = r.outcome == nil ? nil : started.addingTimeInterval(TimeInterval(minutes * 60))
            try? cravings.append(Craving(timestamp: started, delayMinutes: minutes,
                                         startedAt: started, endedAt: ended, outcome: r.outcome,
                                         wasPrepared: r.prepared,
                                         recommendedKind: r.used, usedKind: r.used, didEscalate: false,
                                         triggerCategory: r.trigger, triggerSource: .claude,
                                         planFollowThrough: r.plan))
        }
    }
}

/// A tiny deterministic LCG — reproducible demo data without importing anything.
private struct SeededRNG {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    private mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }

    /// Uniform double in [0, 1).
    mutating func double() -> Double { Double(next() >> 11) / Double(1 << 53) }

    /// Uniform integer in the inclusive range.
    mutating func int(inRange range: ClosedRange<Int>) -> Int {
        let span = range.upperBound - range.lowerBound + 1
        return range.lowerBound + Int(next() % UInt64(span))
    }
}
#endif

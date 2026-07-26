import Foundation

/// Deterministic personal-patterns aggregation (personal-patterns contract §3, §4).
/// Pure; reads resolved `Craving` history only; owns every number, threshold, tier,
/// and eligibility decision. No `Date()`, no RNG. Observational only — it computes
/// counts and coverage, never causal claims.
///
/// Design notes (Agent A — formulas the contract left to the engine):
/// - **Resolved only.** A craving counts toward a rate iff `outcome != nil`;
///   `passed == (outcome == .resisted)`. Unresolved/dismissed never enter rates.
/// - **Context key.** `triggerCategory` when present and not `.unknown` (key = its
///   `rawValue`, e.g. `"social"`); otherwise the time-of-day bucket the moment fell
///   in (`"tod:<index>"`), reusing the `RecoveryEngine` `calendar.component(.hour:)`
///   / `config.bucketHours` bucketing. Each key gets one deterministic human label.
/// - **contextIntervention findings.** Group resolved cravings by
///   (contextKey, `usedKind.code`); `passed/total`, `distinctDays` = distinct
///   `startOfDay(startedAt)`. Tier: `.moderate` when `total ≥ minAttemptsModerate`
///   AND `distinctDays ≥ minDistinctDaysModerate`; else `.early` when
///   `total ≥ minAttemptsEarly` AND `distinctDays ≥ minDistinctDaysEarly`; else
///   suppressed (no finding). Cravings with `usedKind == nil` cannot be attributed to
///   an intervention, so they never enter this grouping (they still feed span,
///   hardest-context, comparison, and plans-honoured).
/// - **Learning (cold-start, P4).** Per context that produced NO shown finding but
///   has ≥ 1 attributable resolved attempt: `attemptsSoFar` = the leading
///   intervention's resolved count in that context; `attemptsNeeded =
///   max(0, minAttemptsEarly − attemptsSoFar)`. A `0` means the count gate is met but
///   the distinct-day gate is not — the copy phrases that as "across different days".
/// - **hardestContext.** Within the last `recencyWindowDays`, the context with the
///   most resolved cravings whose in-window pass rate is below
///   `hardestContextMaxPassRate` (0.5), requiring `≥ minRecencyAttempts` in-window.
///   Observational only ("has been harder lately"); at most one.
/// - **preparedComparison.** Overall prepared vs. unprepared arms over resolved
///   cravings; shown only when BOTH arms `≥ minComparisonSamplesPerArm` AND logging
///   is not `.unstable` (reusing the `RecoveryEngine` logging-consistency guard).
///   Arms within `tieMargin` are flagged `.tiedResults` and read as "similar", never
///   ranked "better".
/// - **plansHonoured (§5, P5).** Over prepared moments (`planFollowThrough !=
///   .notApplicable`) inside the recency window — independent of `outcome`, so a
///   `.followed` + `.gaveIn` craving contributes here AND is a non-pass in rates.
/// - **Ranking.** Shown findings by coverage (`totalCount`) desc, then recency
///   (`observationEnd`) desc, then `id` asc — fully deterministic.
public enum PersonalPatternsEngine {

    /// A context's in-window pass rate must be strictly below this to be flagged the
    /// "harder lately" context. Engine-owned constant (the frozen `PersonalPatternsConfig`
    /// shape is fixed, so this honest threshold lives here rather than as a config knob).
    private static let hardestContextMaxPassRate = 0.5

    public static func report(cravings: [Craving], now: Date,
                              calendar: Calendar = .current,
                              config: PersonalPatternsConfig = .default) -> PersonalPatternsReport {

        // §3 — only resolved cravings count toward rates.
        let resolved = cravings.filter { $0.outcome != nil }

        // Report-level span/coverage is over the resolved set (the moments that count).
        let resolvedStarts = resolved.map(\.startedAt)
        let observationStart = resolvedStarts.min()
        let observationEnd = resolvedStarts.max()
        let reportDistinctDays = Set(resolved.map { calendar.startOfDay(for: $0.startedAt) }).count

        var findings: [PersonalPatternFinding] = []
        var learning: [LearningState] = []

        // MARK: contextIntervention findings + per-context learning

        // Group resolved, attributable cravings by (contextKey, intervention code).
        struct GroupKey: Hashable { let contextKey: String; let code: String }
        var groups: [GroupKey: [Craving]] = [:]
        var contextLabels: [String: String] = [:]
        var interventionLabels: [String: String] = [:]

        for c in resolved {
            let (ck, cl) = contextInfo(c, calendar: calendar, config: config)
            contextLabels[ck] = cl
            guard let used = c.usedKind else { continue }
            let key = GroupKey(contextKey: ck, code: used.code)
            interventionLabels[used.code] = interventionLabel(for: used)
            groups[key, default: []].append(c)
        }

        var contextHasFinding: [String: Bool] = [:]
        var contextBestTotal: [String: Int] = [:]

        // Deterministic iteration order (contextKey, then code).
        let orderedKeys = groups.keys.sorted { a, b in
            a.contextKey == b.contextKey ? a.code < b.code : a.contextKey < b.contextKey
        }
        for key in orderedKeys {
            let cravs = groups[key]!
            let total = cravs.count
            let passed = cravs.filter { $0.outcome == .resisted }.count
            let days = Set(cravs.map { calendar.startOfDay(for: $0.startedAt) }).count
            let starts = cravs.map(\.startedAt)
            let start = starts.min()!
            let end = starts.max()!
            let confidence = tier(total: total, distinctDays: days, config: config)

            contextBestTotal[key.contextKey] = max(contextBestTotal[key.contextKey] ?? 0, total)
            if contextHasFinding[key.contextKey] == nil { contextHasFinding[key.contextKey] = false }

            if confidence != .none {
                contextHasFinding[key.contextKey] = true
                findings.append(PersonalPatternFinding(
                    id: "contextIntervention|\(key.contextKey)|\(key.code)",
                    kind: .contextIntervention,
                    contextLabel: contextLabels[key.contextKey] ?? key.contextKey,
                    interventionLabel: interventionLabels[key.code],
                    passedCount: passed, totalCount: total, distinctDays: days,
                    observationStart: start, observationEnd: end,
                    confidence: confidence, comparison: nil, limitationReason: nil))
            }
        }

        // Cold-start: one learning state per context with no shown finding (P4).
        for ck in contextBestTotal.keys.sorted() {
            if contextHasFinding[ck] == true { continue }
            let best = contextBestTotal[ck] ?? 0
            let needed = max(0, config.minAttemptsEarly - best)
            learning.append(LearningState(id: "learning|\(ck)",
                                          contextLabel: contextLabels[ck] ?? ck,
                                          attemptsSoFar: best, attemptsNeeded: needed))
        }
        // Closest-to-an-observation first, then a stable label tie-break.
        learning.sort { a, b in
            a.attemptsSoFar == b.attemptsSoFar ? a.id < b.id : a.attemptsSoFar > b.attemptsSoFar
        }

        // MARK: hardestContext (recency window, low pass rate)

        if let windowStart = calendar.date(byAdding: .day, value: -config.recencyWindowDays, to: now) {
            let inWindow = resolved.filter { $0.startedAt >= windowStart }
            var byContext: [String: [Craving]] = [:]
            for c in inWindow {
                let (ck, cl) = contextInfo(c, calendar: calendar, config: config)
                contextLabels[ck] = cl
                byContext[ck, default: []].append(c)
            }
            var best: (key: String, total: Int, passed: Int, days: Int, start: Date, end: Date, rate: Double)?
            for ck in byContext.keys.sorted() {
                let cravs = byContext[ck]!
                let total = cravs.count
                guard total >= config.minRecencyAttempts else { continue }
                let passed = cravs.filter { $0.outcome == .resisted }.count
                let rate = Double(passed) / Double(total)
                guard rate < hardestContextMaxPassRate else { continue }
                let days = Set(cravs.map { calendar.startOfDay(for: $0.startedAt) }).count
                let starts = cravs.map(\.startedAt)
                let candidate = (ck, total, passed, days, starts.min()!, starts.max()!, rate)
                // Most in-window cravings wins; ties → lower pass rate, then key order.
                if let b = best {
                    if total > b.total || (total == b.total && rate < b.rate) {
                        best = candidate
                    }
                } else {
                    best = candidate
                }
            }
            if let b = best {
                // Gated by `minRecencyAttempts`, not the tier; floor at `.early`.
                let t = tier(total: b.total, distinctDays: b.days, config: config)
                let confidence: PatternConfidence = (t == .none) ? .early : t
                findings.append(PersonalPatternFinding(
                    id: "hardestContext|\(b.key)|",
                    kind: .hardestContext,
                    contextLabel: contextLabels[b.key] ?? b.key,
                    interventionLabel: nil,
                    passedCount: b.passed, totalCount: b.total, distinctDays: b.days,
                    observationStart: b.start, observationEnd: b.end,
                    confidence: confidence, comparison: nil, limitationReason: nil))
            }
        }

        // MARK: preparedComparison (both arms qualified + stable logging)

        let prepared = resolved.filter { $0.wasPrepared }
        let unprepared = resolved.filter { !$0.wasPrepared }
        let loggingStable = RecoveryEngine.insight(puffs: [], cravings: cravings,
                                                   now: now, calendar: calendar).loggingConsistency != .unstable
        if prepared.count >= config.minComparisonSamplesPerArm,
           unprepared.count >= config.minComparisonSamplesPerArm,
           loggingStable {
            let aTotal = prepared.count
            let bTotal = unprepared.count
            let aPassed = prepared.filter { $0.outcome == .resisted }.count
            let bPassed = unprepared.filter { $0.outcome == .resisted }.count
            let rateA = Double(aPassed) / Double(aTotal)
            let rateB = Double(bPassed) / Double(bTotal)
            let limitation: LimitationReason? = abs(rateA - rateB) <= config.tieMargin ? .tiedResults : nil
            let all = prepared + unprepared
            let days = Set(all.map { calendar.startOfDay(for: $0.startedAt) }).count
            let starts = all.map(\.startedAt)
            let confidence: PatternConfidence =
                (aTotal >= config.minAttemptsModerate && bTotal >= config.minAttemptsModerate) ? .moderate : .early
            findings.append(PersonalPatternFinding(
                id: "preparedComparison|overall|",
                kind: .preparedComparison,
                contextLabel: "prepared and unprepared moments",
                interventionLabel: nil,
                passedCount: aPassed + bPassed, totalCount: aTotal + bTotal, distinctDays: days,
                observationStart: starts.min()!, observationEnd: starts.max()!,
                confidence: confidence,
                comparison: PatternComparison(aLabel: "prepared moments", aPassed: aPassed, aTotal: aTotal,
                                              bLabel: "other moments", bPassed: bPassed, bTotal: bTotal),
                limitationReason: limitation))
        }

        // Rank all shown findings: coverage desc, recency desc, id asc.
        findings.sort { a, b in
            if a.totalCount != b.totalCount { return a.totalCount > b.totalCount }
            if a.observationEnd != b.observationEnd { return a.observationEnd > b.observationEnd }
            return a.id < b.id
        }

        // MARK: plansHonoured (§5) — independent of outcome

        var plansHonoured: PlansHonouredSummary?
        if let windowStart = calendar.date(byAdding: .day, value: -config.recencyWindowDays, to: now) {
            let preparedMoments = cravings.filter {
                $0.startedAt >= windowStart && $0.planFollowThrough != .notApplicable
            }
            if !preparedMoments.isEmpty {
                let followed = preparedMoments.filter { $0.planFollowThrough == .followed }.count
                let partial = preparedMoments.filter { $0.planFollowThrough == .partial }.count
                plansHonoured = PlansHonouredSummary(followed: followed, partial: partial,
                                                     preparedTotal: preparedMoments.count,
                                                     windowLabel: recencyLabel(config.recencyWindowDays))
            }
        }

        return PersonalPatternsReport(findings: findings, learning: learning,
                                      plansHonoured: plansHonoured,
                                      observationStart: observationStart, observationEnd: observationEnd,
                                      distinctDays: reportDistinctDays, lastUpdated: now)
    }

    // MARK: - Tiering

    /// Tier for a (context, intervention) group. Checks the higher bar first.
    static func tier(total: Int, distinctDays: Int, config: PersonalPatternsConfig) -> PatternConfidence {
        if total >= config.minAttemptsModerate && distinctDays >= config.minDistinctDaysModerate {
            return .moderate
        }
        if total >= config.minAttemptsEarly && distinctDays >= config.minDistinctDaysEarly {
            return .early
        }
        return .none
    }

    // MARK: - Context derivation

    /// The context key + human label for a craving: the structured trigger when known,
    /// else the time-of-day window bucket (reusing `RecoveryEngine` bucketing).
    static func contextInfo(_ c: Craving, calendar: Calendar,
                            config: PersonalPatternsConfig) -> (key: String, label: String) {
        if let trigger = c.triggerCategory, trigger != .unknown {
            return (trigger.rawValue, triggerLabel(trigger))
        }
        let bucketHours = max(1, config.bucketHours)
        let hour = calendar.component(.hour, from: c.startedAt)
        let bucket = hour / bucketHours
        return ("tod:\(bucket)", windowClockLabel(startHour: bucket * bucketHours, bucketHours: bucketHours))
    }

    /// Deterministic, observational label for each trigger. Reads naturally in
    /// "recorded ___ moments" and "an observation about ___ cravings".
    static func triggerLabel(_ trigger: CravingTrigger) -> String {
        switch trigger {
        case .stress: return "stressful"
        case .emotional: return "low"
        case .social: return "social"
        case .boredom: return "restless"
        case .habit: return "habitual"
        case .celebration: return "celebratory"
        case .alcohol: return "drinking"
        case .work: return "work-related"
        case .unknown: return "unclassified"
        }
    }

    /// A 12-hour clock range for a bucket, e.g. "4–6 PM" / "10 PM–12 AM"
    /// (ported from `RecoveryCopy` so the two surfaces read identically).
    static func windowClockLabel(startHour: Int, bucketHours: Int) -> String {
        func clock(_ hour: Int) -> (hour: Int, period: String) {
            let period = (hour % 24) < 12 ? "AM" : "PM"
            let mod = hour % 12
            return (mod == 0 ? 12 : mod, period)
        }
        let start = clock(startHour)
        let end = clock(startHour + bucketHours)
        if start.period == end.period {
            return "\(start.hour)–\(end.hour) \(end.period)"
        }
        return "\(start.hour) \(start.period)–\(end.hour) \(end.period)"
    }

    // MARK: - Intervention labels

    /// Observational label for the support action used, e.g. "a five-minute pause".
    static func interventionLabel(for kind: InterventionKind) -> String {
        switch kind {
        case .delay(let minutes): return "a \(spellMinutes(minutes))-minute pause"
        case .hold: return "holding on"
        case .tinyAction(let id): return tinyActionLabel(id)
        }
    }

    /// Spells the small delay presets (2/5/10/15) as words; falls back to digits.
    static func spellMinutes(_ m: Int) -> String {
        switch m {
        case 2: return "two"
        case 5: return "five"
        case 10: return "ten"
        case 15: return "fifteen"
        default: return "\(m)"
        }
    }

    static func tinyActionLabel(_ id: String) -> String {
        switch id {
        case "walk": return "a short walk"
        case "water": return "some water"
        case "gum": return "some gum"
        case "stretch": return "a stretch"
        case "teeth": return "brushing your teeth"
        default: return "a Tiny Action"
        }
    }

    // MARK: - Window label

    /// Honest label for the recency window (default 14 → "the past two weeks").
    static func recencyLabel(_ days: Int) -> String {
        if days <= 7 { return "this week" }
        if days <= 14 { return "the past two weeks" }
        return "the past \(days) days"
    }
}

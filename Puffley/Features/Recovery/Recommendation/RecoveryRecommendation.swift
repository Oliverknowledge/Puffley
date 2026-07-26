import Foundation

/// The Recovery Engine's craving recommendation (craving-recommendation contract
/// §2). Pure and deterministic; reads `Craving` history only; evidence-gated
/// (M4). Identical inputs always yield identical output — no `Date()`, no RNG.
public extension RecoveryEngine {

    static func recommendation(cravings: [Craving],
                               tinyActions: [TinyAction],
                               escalationStep: Int,
                               now: Date,
                               calendar: Calendar = .current,
                               config: RecoveryConfig = .default) -> InterventionRecommendation {

        // M5 — past the cap the flow shows final support, not an engine move.
        guard escalationStep < 2 else { return .safeDefault }

        // Same time-of-day bucketing as `insight` (contract §1.3): the "context"
        // is the bucket `now` falls in, and in-context evidence is the resolved
        // cravings whose `startedAt` shares that bucket.
        let bucketHours = max(1, config.bucketHours)
        let bucketCount = (23 / bucketHours) + 1
        let bucket = min(bucketCount - 1, calendar.component(.hour, from: now) / bucketHours)
        let label = windowLabel(bucket: bucket, bucketHours: bucketHours)

        let inContext = cravings.filter { craving in
            guard craving.outcome != nil else { return false }
            let hour = calendar.component(.hour, from: craving.startedAt)
            return min(bucketCount - 1, hour / bucketHours) == bucket
        }
        let inContextUsed = inContext.filter { $0.usedKind != nil }

        // Escalation (step 1): recompute the step-0 move on identical inputs and
        // recommend a DIFFERENT modality — never the just-failed kind. Kept
        // `.defaulting` with truthful in-context counts for the alternate.
        if escalationStep >= 1 {
            let step0 = recommendation(cravings: cravings, tinyActions: tinyActions,
                                       escalationStep: 0, now: now,
                                       calendar: calendar, config: config)
            let alternate = alternateModality(afterStep0: step0.kind, tinyActions: tinyActions)
            return InterventionRecommendation(
                kind: alternate, confidence: .defaulting,
                evidence: evidence(for: alternate, inContext: inContextUsed, windowLabel: label))
        }

        // §2 — evidence-before-adaptive: below the sample floor, the safe default
        // 5-minute delay with no personalised claim (thin in-context counts only).
        guard inContextUsed.count >= config.minRecommendationSamples else {
            let kind = InterventionKind.delay(minutes: 5)
            return InterventionRecommendation(
                kind: kind, confidence: .defaulting,
                evidence: evidence(for: kind, inContext: inContextUsed, windowLabel: label))
        }

        // Threshold met — rank the kinds the user actually used in this context by
        // pass rate, with the deterministic tie-break, and pick the winner.
        let ranked = rankedKinds(inContextUsed)
        let winner = ranked[0]
        let winnerEvidence = RecommendationEvidence(
            windowLabel: label, usedCount: winner.used, passedCount: winner.passed)

        // §2 — `.established` needs a clear per-user winner: a pass-rate margin over
        // the runner-up AND both winner and runner-up at/above the sample floor.
        if let runnerUp = ranked.dropFirst().first,
           winner.used >= config.minRecommendationSamples,
           runnerUp.used >= config.minRecommendationSamples,
           (winner.passRate - runnerUp.passRate) >= config.minRecommendationDominanceMargin {
            return InterventionRecommendation(kind: winner.kind, confidence: .established,
                                              evidence: winnerEvidence)
        }

        // Threshold met but no dominant winner → `.emerging`.
        return InterventionRecommendation(kind: winner.kind, confidence: .emerging,
                                          evidence: winnerEvidence)
    }

    // MARK: - Ranking

    /// One kind's in-context tally. `passRate` is defined because a ranked kind
    /// always has `used >= 1` (it appeared as a `usedKind`).
    private struct KindStat {
        let kind: InterventionKind
        let used: Int
        let passed: Int
        var passRate: Double { Double(passed) / Double(used) }
    }

    /// Kinds used in this context, best first. Deterministic total order: higher
    /// pass rate → primary before secondary (`isPrimary`) → lower `code`
    /// lexicographically. Codes are unique per kind, so the order is total (no RNG).
    private static func rankedKinds(_ inContextUsed: [Craving]) -> [KindStat] {
        var order: [InterventionKind] = []
        for craving in inContextUsed {
            guard let kind = craving.usedKind, !order.contains(kind) else { continue }
            order.append(kind)
        }
        let stats = order.map { kind -> KindStat in
            let used = inContextUsed.filter { $0.usedKind == kind }
            let passed = used.filter { $0.outcome == .resisted }.count
            return KindStat(kind: kind, used: used.count, passed: passed)
        }
        return stats.sorted { a, b in
            if a.passRate != b.passRate { return a.passRate > b.passRate }
            if a.kind.isPrimary != b.kind.isPrimary { return a.kind.isPrimary }
            return a.kind.code < b.kind.code
        }
    }

    // MARK: - Escalation

    /// The step-1 alternate: a modality different from the step-0 kind. A primary
    /// (`.delay`/`.hold`) → the first Tiny Action, or the OTHER primary when the
    /// list is empty; a Tiny Action → a 5-minute delay. Never equals the step-0 kind.
    private static func alternateModality(afterStep0 kind: InterventionKind,
                                          tinyActions: [TinyAction]) -> InterventionKind {
        switch kind {
        case .delay, .hold:
            if let first = tinyActions.first { return .tinyAction(id: first.id) }
            if case .hold = kind { return .delay(minutes: 5) }
            return .hold
        case .tinyAction:
            return .delay(minutes: 5)
        }
    }

    // MARK: - Evidence

    /// Truthful in-context counts for one kind, computed the same way the
    /// recommendation itself computes them: same bucketing, same resolved-only
    /// filter, same window label.
    ///
    /// Exposed for callers that substitute a different kind after the engine has
    /// chosen (a clinician's Continuity Plan narrowing the move). Such a caller must
    /// never carry the original kind's evidence across onto a different kind — that
    /// would attach one move's history to another — so it re-derives it here.
    static func evidence(for kind: InterventionKind, cravings: [Craving], now: Date,
                         calendar: Calendar = .current,
                         config: RecoveryConfig = .default) -> RecommendationEvidence {
        let bucketHours = max(1, config.bucketHours)
        let bucketCount = (23 / bucketHours) + 1
        let bucket = min(bucketCount - 1, calendar.component(.hour, from: now) / bucketHours)
        let inContext = cravings.filter { craving in
            guard craving.outcome != nil, craving.usedKind != nil else { return false }
            let hour = calendar.component(.hour, from: craving.startedAt)
            return min(bucketCount - 1, hour / bucketHours) == bucket
        }
        return evidence(for: kind, inContext: inContext,
                        windowLabel: windowLabel(bucket: bucket, bucketHours: bucketHours))
    }

    /// Truthful in-context counts for one kind — never a number not derived from
    /// the in-context resolved cravings. `usedCount`/`passedCount` may be 0.
    private static func evidence(for kind: InterventionKind, inContext: [Craving],
                                 windowLabel: String?) -> RecommendationEvidence {
        let used = inContext.filter { $0.usedKind == kind }
        let passed = used.filter { $0.outcome == .resisted }.count
        return RecommendationEvidence(windowLabel: windowLabel,
                                      usedCount: used.count, passedCount: passed)
    }

    // MARK: - Window label (mirrors `RecoveryCopy.windowText`, §1.3)

    /// A human label for the current bucket, e.g. "4–6 PM" / "10 PM–12 AM",
    /// matching the risk-window rendering so the moment and insight speak alike.
    private static func windowLabel(bucket: Int, bucketHours: Int) -> String {
        let startHour = bucket * bucketHours
        let endHour = startHour + bucketHours
        let start = clock(startHour)
        let end = clock(endHour)
        if start.period == end.period {
            return "\(start.hour)–\(end.hour) \(end.period)"
        }
        return "\(start.hour) \(start.period)–\(end.hour) \(end.period)"
    }

    /// Hour in `0...24` → 12-hour clock face + period. `0`/`24` are midnight
    /// (12 AM); `12` is noon (12 PM).
    private static func clock(_ hour: Int) -> (hour: Int, period: String) {
        let period = (hour % 24) < 12 ? "AM" : "PM"
        let mod = hour % 12
        let face = mod == 0 ? 12 : mod
        return (face, period)
    }
}

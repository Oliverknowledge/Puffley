import Foundation

/// Pure, deterministic derivation of a `RecoveryInsight` from the raw stores'
/// value types (contract §1, §2, §3b, §6). No `Date()`, no SwiftData/SwiftUI —
/// every date arrives as `now`, and callers pass an explicit `calendar` so
/// day/hour boundaries are testable under any timezone. Reads its inputs only;
/// mutates nothing.
public enum RecoveryEngine {

    /// Observe (contract §5): derive the strongest supported risk window, or a
    /// `nil` window when the evidence is too weak. See contract §2 for the exact
    /// gates and §3b for the logging-consistency guard.
    public static func insight(puffs: [PuffEntry],
                               cravings: [Craving],
                               now: Date,
                               calendar: Calendar = .current,
                               config: RecoveryConfig = .default) -> RecoveryInsight {

        // §1.2 — the risk-event set E. Each event is weight 1: we deliberately
        // ignore `PuffEntry.count` and `isEstimate` so a single `+5` estimate
        // cannot dominate a window. We detect *when* vulnerability clusters,
        // not *how much* (frozen decision, data honesty / Principle 2).
        let eventDates: [Date] = puffs.map(\.timestamp) + cravings.map(\.startedAt)
        let totalEvents = eventDates.count

        let bucketHours = max(1, config.bucketHours)
        // 12 buckets/day at the default 2h; index = floor(localHour / bucketHours).
        let bucketCount = (23 / bucketHours) + 1

        // §3 — no events at all: nothing safe to display, and no fabricated numbers.
        guard totalEvents > 0 else {
            let evidence = InsightEvidence(totalEvents: 0, observationSpanDays: 0, loggedDays: 0,
                                           bucketCounts: Array(repeating: 0, count: bucketCount),
                                           bucketHours: bucketHours)
            return RecoveryInsight(riskWindow: nil, confidence: .insufficient,
                                   loggingConsistency: .unknown, dataState: .empty,
                                   comparison: nil, evidence: evidence)
        }

        // §1.3 — bucket each event by the wall-clock local hour the user
        // actually experienced. `calendar.component(.hour:)` reads the hour under
        // the injected timezone with no DST re-correction of historical events.
        var counts = [Int](repeating: 0, count: bucketCount)
        var bucketDays = [Set<Date>](repeating: [], count: bucketCount)
        var loggedDaySet = Set<Date>()
        var eventDays: [Date] = []
        eventDays.reserveCapacity(totalEvents)

        var earliest = eventDates[0]
        for date in eventDates {
            if date < earliest { earliest = date }
            let day = calendar.startOfDay(for: date)
            eventDays.append(day)
            loggedDaySet.insert(day)
            let hour = calendar.component(.hour, from: date)
            let bucket = min(bucketCount - 1, hour / bucketHours)
            counts[bucket] += 1
            bucketDays[bucket].insert(day)
        }

        // §2 — span is the inclusive calendar-day span from the earliest event's
        // day to `now`'s day. Clamped to at least 1 (an event on `now`'s day).
        let earliestDay = calendar.startOfDay(for: earliest)
        let nowDay = calendar.startOfDay(for: now)
        let dayDiff = calendar.dateComponents([.day], from: earliestDay, to: nowDay).day ?? 0
        let span = max(1, dayDiff + 1)

        // §2 — top bucket (c1) with the deterministic tie-break: ascending scan
        // with a strict `>` keeps the EARLIER (lower startHour) bucket on ties.
        var topIndex = 0
        for b in 1..<bucketCount where counts[b] > counts[topIndex] {
            topIndex = b
        }
        let c1 = counts[topIndex]
        // Runner-up (c2) = highest count among the remaining buckets. A tie for
        // top leaves the equal bucket here, so `c1 == c2` and Gate 2 suppresses.
        var c2 = 0
        for b in 0..<bucketCount where b != topIndex {
            if counts[b] > c2 { c2 = counts[b] }
        }
        let topDays = bucketDays[topIndex].count

        let evidence = InsightEvidence(totalEvents: totalEvents, observationSpanDays: span,
                                       loggedDays: loggedDaySet.count, bucketCounts: counts,
                                       bucketHours: bucketHours)

        // §2 — dataState is independent of dominance so the UI can tell "still
        // learning" from "learning, but no single window stands out yet."
        let dataState: DataState
        if totalEvents < config.minTotalEvents || span < config.minSpanDays {
            dataState = .sparse
        } else {
            dataState = .sufficient
        }

        let loggingConsistency = consistency(eventDays: eventDays, earliestDay: earliestDay,
                                             span: span, calendar: calendar, config: config)

        // §2 — Gate 1 (sufficiency) then Gate 2 (dominance). Both must pass for
        // a window; otherwise the engine names none (§3).
        let gate1 = totalEvents >= config.minTotalEvents
            && span >= config.minSpanDays
            && topDays >= config.minDistinctDaysTopBucket
        let gate2 = Double(c1) >= config.dominanceRatio * Double(c2)
            && (c1 - c2) >= config.minDominanceMargin

        let riskWindow: RiskWindow?
        let confidence: InsightConfidence
        if gate1 && gate2 {
            let startHour = topIndex * bucketHours
            riskWindow = RiskWindow(startHour: startHour,
                                    endHour: startHour + bucketHours,
                                    eventCount: c1, distinctDays: topDays, runnerUpCount: c2)
            // §2 — promote to `.established` only when strongly dominant AND with
            // enough total events; otherwise `.tentative` (softer, still factual).
            let established = Double(c1) >= config.establishedRatio * Double(c2)
                && totalEvents >= config.establishedMinEvents
            confidence = established ? .established : .tentative
        } else {
            riskWindow = nil
            confidence = .insufficient
        }

        // §6 / §3b — the descriptive comparison, suppressed entirely when logging
        // is unstable (it must not read as an improvement claim). The risk window
        // is unaffected: an observed cluster asserts nothing about improvement.
        var comparison = preparedness(cravings: cravings, calendar: calendar, config: config)
        if loggingConsistency == .unstable { comparison = nil }

        return RecoveryInsight(riskWindow: riskWindow, confidence: confidence,
                               loggingConsistency: loggingConsistency, dataState: dataState,
                               comparison: comparison, evidence: evidence)
    }

    /// Measure (contract §6): descriptive prepared-vs-unprepared outcomes, never
    /// causal. `nil` when either arm has `< config.minComparisonSamples`. Derived
    /// from resolved (`outcome != nil`) cravings only, split by `wasPrepared`.
    public static func preparedness(cravings: [Craving],
                                    calendar: Calendar,
                                    config: RecoveryConfig = .default) -> PreparednessComparison? {
        // `calendar` is part of the frozen signature; the split is purely by
        // `wasPrepared` and outcome, so no time bucketing is needed here.
        _ = calendar
        let resolved = cravings.filter { $0.outcome != nil }
        let prepared = resolved.filter { $0.wasPrepared }
        let unprepared = resolved.filter { !$0.wasPrepared }
        guard prepared.count >= config.minComparisonSamples,
              unprepared.count >= config.minComparisonSamples else { return nil }
        let preparedResisted = prepared.filter { $0.outcome == .resisted }.count
        let unpreparedResisted = unprepared.filter { $0.outcome == .resisted }.count
        return PreparednessComparison(preparedResisted: preparedResisted,
                                      preparedTotal: prepared.count,
                                      unpreparedResisted: unpreparedResisted,
                                      unpreparedTotal: unprepared.count)
    }

    /// §3b — the logging-consistency guard. Splits the observation window into an
    /// earlier and recent half by calendar days; `density(half) =
    /// distinctLoggedDays / calendarDays`. `.unstable` iff the recent half falls
    /// below the floor OR drops sharply against the earlier half; `.unknown` when
    /// the span is too short to split (`span < minSpanDays`); `.stable` otherwise.
    private static func consistency(eventDays: [Date], earliestDay: Date, span: Int,
                                    calendar: Calendar, config: RecoveryConfig) -> LoggingConsistency {
        guard span >= config.minSpanDays else { return .unknown }
        let halfDays = span / 2
        guard halfDays > 0,
              let midDate = calendar.date(byAdding: .day, value: halfDays, to: earliestDay) else {
            return .unknown
        }
        let earlierCalendarDays = halfDays
        let recentCalendarDays = span - halfDays
        guard earlierCalendarDays > 0, recentCalendarDays > 0 else { return .unknown }

        let earlierDistinct = Set(eventDays.filter { $0 < midDate }).count
        let recentDistinct = Set(eventDays.filter { $0 >= midDate }).count
        let earlierDensity = Double(earlierDistinct) / Double(earlierCalendarDays)
        let recentDensity = Double(recentDistinct) / Double(recentCalendarDays)

        if recentDensity < config.consistencyFloor
            || recentDensity < config.consistencyDropRatio * earlierDensity {
            return .unstable
        }
        return .stable
    }
}

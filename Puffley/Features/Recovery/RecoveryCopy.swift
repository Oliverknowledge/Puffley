import Foundation

/// Pure, mode-aware copy generation for the recovery surfaces (contract §4).
/// Returns plain `String`s (no SwiftUI) so every sentence is unit-testable and
/// can be scanned for forbidden causal/improvement language (contract §3b,
/// `NoImprovementClaimTests`). Copy NEVER fabricates a number absent from the
/// insight (the `InsightEvidence` and the derived `RiskWindow`), and produces
/// NO trend / graduation / "disappeared" / "went down" / "beat" language in any
/// mode — this phase asserts observed facts only, never improvement or causality.
public enum RecoveryCopy {

    /// The headline observation, e.g. "Your most-recorded window is 4–6 PM."
    /// Empty string when there is no window to describe or in `.minimal`.
    public static func headline(_ insight: RecoveryInsight, mode: PresentationMode) -> String {
        guard mode != .minimal, let window = insight.riskWindow else { return "" }
        let base = "Your most-recorded window is \(windowText(window))."
        // §4 — Encouraging adds a restrained, non-causal, non-identity lead-in,
        // and ONLY when logging is stable; otherwise it falls back to factual.
        if mode == .encouraging && insight.loggingConsistency == .stable {
            return "You've been logging consistently. " + base
        }
        return base
    }

    /// The supporting evidence line, e.g. "23 records across 14 days."
    /// Numbers come straight from the insight — the window's own event count and
    /// the observation span; nothing is invented.
    public static func evidenceLine(_ insight: RecoveryInsight, mode: PresentationMode) -> String {
        guard mode != .minimal, let window = insight.riskWindow else { return "" }
        // Unambiguous: these are the events IN THAT WINDOW, across the window's
        // own days — never read as the total (the total lives in the evidence
        // sheet). Uses the window's `distinctDays`, not the observation span.
        let events = window.eventCount
        let days = window.distinctDays
        return "\(events) logged \(pluralized(events, "event")) in that window, across \(days) \(pluralized(days, "day"))."
    }

    /// The calm learning/sparse/inconsistent state line (contract §7). Shown only
    /// when there is no window to name; describes the absence of a claim without
    /// pressuring the user to log or implying anything about improvement.
    public static func learningState(_ insight: RecoveryInsight, mode: PresentationMode) -> String {
        guard mode != .minimal else { return "" }
        guard insight.riskWindow == nil else { return "" }
        switch insight.dataState {
        case .empty, .sparse:
            return "Puffley is still learning your rhythm."
        case .sufficient:
            if insight.loggingConsistency == .unstable {
                return "Puffley needs a bit more consistent information first."
            }
            return "No single window stands out yet."
        }
    }

    /// The explicit preparation prompt, e.g. "Prepare a 5-minute delay for this window?"
    public static func offerPrompt(minutes: Int, mode: PresentationMode) -> String {
        guard mode != .minimal else { return "" }
        return "Prepare a \(minutes)-minute delay for this window?"
    }

    /// The descriptive comparison line (contract §6), or empty when `nil`. Two
    /// side-by-side observed rates, labelled as observation — never "preparing works".
    public static func comparisonLine(_ comparison: PreparednessComparison?) -> String {
        guard let comparison else { return "" }
        return "In prepared windows: \(comparison.preparedResisted) of \(comparison.preparedTotal) passed. "
            + "In other windows: \(comparison.unpreparedResisted) of \(comparison.unpreparedTotal)."
    }

    /// A colour-free, single-sentence accessibility summary of the whole insight.
    /// Empty in `.minimal` (the opt-out variant — no interpretation at all).
    public static func accessibilitySummary(_ insight: RecoveryInsight, mode: PresentationMode) -> String {
        guard mode != .minimal else { return "" }
        if insight.riskWindow != nil {
            let parts = [headline(insight, mode: mode), evidenceLine(insight, mode: mode)]
            return parts.filter { !$0.isEmpty }.joined(separator: " ")
        }
        let learning = learningState(insight, mode: mode)
        return learning.isEmpty ? "Puffley is still learning your rhythm." : learning
    }

    // MARK: - Window rendering (§1.3)

    /// Renders a bucket as a 12-hour-clock range with no minutes, e.g. "4–6 PM",
    /// "12–2 AM", or "10 PM–12 AM" when the period changes across the boundary.
    private static func windowText(_ window: RiskWindow) -> String {
        let start = clock(window.startHour)
        let end = clock(window.endHour)
        if start.period == end.period {
            return "\(start.hour)–\(end.hour) \(end.period)"
        }
        return "\(start.hour) \(start.period)–\(end.hour) \(end.period)"
    }

    /// Converts an hour in `0...24` to a 12-hour clock face + period. `0`/`24`
    /// are midnight (12 AM); `12` is noon (12 PM).
    private static func clock(_ hour: Int) -> (hour: Int, period: String) {
        let period = (hour % 24) < 12 ? "AM" : "PM"
        let mod = hour % 12
        let face = mod == 0 ? 12 : mod
        return (face, period)
    }

    private static func pluralized(_ count: Int, _ singular: String) -> String {
        count == 1 ? singular : singular + "s"
    }
}

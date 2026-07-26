import Foundation

/// Derives the optional descriptive facts for a `ClaudeMomentPacket` from the
/// user's own resolved craving history (craving-recommendation contract §8).
/// Pure and deterministic; descriptive, never causal or predictive. Returns
/// `nil` on thin data (M4) so the packet — and therefore any line citing these
/// facts — makes no claim the evidence can't support.
public enum MomentFacts {

    /// The user's typical craving length in seconds: the median duration of
    /// resolved cravings that have both a start and an end. `nil` when fewer than
    /// `minSamples` such cravings exist. Median, not mean, so one very long
    /// episode can't skew "typical".
    public static func typicalCravingSeconds(cravings: [Craving], minSamples: Int = 3) -> Int? {
        let durations = cravings.compactMap { craving -> Double? in
            guard craving.outcome != nil, let endedAt = craving.endedAt else { return nil }
            let seconds = endedAt.timeIntervalSince(craving.startedAt)
            return seconds > 0 ? seconds : nil
        }.sorted()
        guard durations.count >= minSamples else { return nil }
        let mid = durations.count / 2
        let median = durations.count.isMultiple(of: 2)
            ? (durations[mid - 1] + durations[mid]) / 2
            : durations[mid]
        return Int(median.rounded())
    }

    /// How often the user's recent cravings passed: `passed`/`total` over the most
    /// recent `window` resolved cravings (by `startedAt`). `nil` when fewer than
    /// `minSamples` resolved cravings exist. Descriptive count only — never a rate
    /// claim or a before/after comparison.
    public static func recentPassRate(cravings: [Craving], window: Int = 10, minSamples: Int = 3) -> PassRateFacts? {
        let resolved = cravings
            .filter { $0.outcome != nil }
            .sorted { $0.startedAt > $1.startedAt }
            .prefix(window)
        guard resolved.count >= minSamples else { return nil }
        let passed = resolved.filter { $0.outcome == .resisted }.count
        return PassRateFacts(passed: passed, total: resolved.count)
    }
}

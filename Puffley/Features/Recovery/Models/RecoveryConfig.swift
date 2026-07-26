import Foundation

/// Tunable thresholds for `RecoveryEngine` (contract §2, §3b, §6). Every number
/// the engine gates on lives here so it stays configurable and testable — no
/// magic constants buried in the logic. The defaults are the contract's frozen
/// starting values, validated against the seeded demo dataset.
public struct RecoveryConfig: Equatable, Sendable {
    /// Width of each time-of-day bucket, in hours (12 buckets/day at 2). No fake
    /// precision — a window is a bucket, never a point (contract §1.3).
    public let bucketHours: Int

    // Gate 1 — data sufficiency (contract §2).
    public let minTotalEvents: Int              // |E| ≥ this
    public let minSpanDays: Int                 // earliest event … now ≥ this
    public let minDistinctDaysTopBucket: Int    // guards against one binge day

    // Gate 2 — dominance (contract §2). Both must hold.
    public let dominanceRatio: Double           // c1 ≥ ratio · c2
    public let minDominanceMargin: Int          // c1 − c2 ≥ this

    // Confidence promotion to `.established` (contract §2).
    public let establishedRatio: Double         // c1 ≥ ratio · c2, and …
    public let establishedMinEvents: Int        // … |E| ≥ this

    // Logging-consistency guard (contract §3b).
    public let consistencyFloor: Double         // recent-half density floor
    public let consistencyDropRatio: Double     // recent < ratio · earlier ⇒ unstable

    // Preparedness comparison (contract §6).
    public let minComparisonSamples: Int        // per arm, else nil

    // Craving recommendation — evidence-before-adaptive gating (contract §2, M4).
    /// Minimum in-context used-count before the engine leaves `.defaulting` and
    /// ranks a per-user move. Below this, copy makes no personalised claim; at or
    /// above it the engine may pick `.emerging`/`.established` (default 5).
    public let minRecommendationSamples: Int
    /// Pass-rate margin the top kind must clear over the runner-up (both with
    /// `≥ minRecommendationSamples` uses) to promote to `.established`. Expressed
    /// as an absolute difference in pass rate, in `0...1` (default 0.2 = 20 pts).
    public let minRecommendationDominanceMargin: Double

    public init(bucketHours: Int = 2,
                minTotalEvents: Int = 15,
                minSpanDays: Int = 14,
                minDistinctDaysTopBucket: Int = 3,
                dominanceRatio: Double = 1.5,
                minDominanceMargin: Int = 3,
                establishedRatio: Double = 2.0,
                establishedMinEvents: Int = 20,
                consistencyFloor: Double = 0.35,
                consistencyDropRatio: Double = 0.5,
                minComparisonSamples: Int = 5,
                minRecommendationSamples: Int = 5,
                minRecommendationDominanceMargin: Double = 0.2) {
        self.bucketHours = bucketHours
        self.minTotalEvents = minTotalEvents
        self.minSpanDays = minSpanDays
        self.minDistinctDaysTopBucket = minDistinctDaysTopBucket
        self.dominanceRatio = dominanceRatio
        self.minDominanceMargin = minDominanceMargin
        self.establishedRatio = establishedRatio
        self.establishedMinEvents = establishedMinEvents
        self.consistencyFloor = consistencyFloor
        self.consistencyDropRatio = consistencyDropRatio
        self.minComparisonSamples = minComparisonSamples
        self.minRecommendationSamples = minRecommendationSamples
        self.minRecommendationDominanceMargin = minRecommendationDominanceMargin
    }

    public static let `default` = RecoveryConfig()
}

import Foundation

/// The five states the Today screen renders. Thresholds are integer
/// arithmetic, never floating point, so "80% of target" lands on the exact
/// same day regardless of `target`'s magnitude.
public enum TodayStatus: Equatable, Sendable {
    case empty       // no entries today (count == 0)
    case normal      // 0 < count, below the near-limit threshold
    case nearLimit   // count >= 80% of target, but < target
    case atLimit     // count == target
    case overLimit   // count > target
}

/// Derived, read-only view of "today" — never stored, always recomputed
/// from `PuffEntry` rows plus the injected `TaperPlan` (`TodayState.compute`).
public struct TodaySnapshot: Equatable, Sendable {
    public let count: Int              // sum of today's entry counts
    public let target: Int             // curveTarget(today)
    public let remaining: Int          // target - count (SIGNED; negative when over). Display clamps.
    public let status: TodayStatus
    public let nextTarget: Int         // curveTarget(tomorrow) — the "next planned target"
    public let containsEstimates: Bool // true iff >=1 of today's entries isEstimate
    public let canUndo: Bool           // an in-session most-recent entry exists to undo

    public init(count: Int, target: Int, remaining: Int, status: TodayStatus,
                nextTarget: Int, containsEstimates: Bool, canUndo: Bool) {
        self.count = count
        self.target = target
        self.remaining = remaining
        self.status = status
        self.nextTarget = nextTarget
        self.containsEstimates = containsEstimates
        self.canUndo = canUndo
    }
}

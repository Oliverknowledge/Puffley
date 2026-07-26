import Foundation

/// How heavy today's load has become, as a six-step ramp from "barely there"
/// to "full and heavy".
///
/// This is the **one** mascot treatment that reacts to a single day's number.
/// `PuffleyMascotState`'s four expressions still may not (`docs/ui-spec.md`
/// §7) — that rule governs the four-state expression set, and this ramp is a
/// different object with a different job. It appears on Today only.
///
/// `rawValue` is the stage index and backs the asset name
/// (`"MascotLoad" + rawValue`); the six imagesets are baseline- and
/// scale-normalised against each other, so the cloud's growth is carried by
/// the artwork rather than by a per-stage frame size.
///
/// Thresholds are integer arithmetic, never floating point — the same
/// discipline `TodaySnapshot` applies — so a stage boundary lands on the exact
/// same count regardless of `target`'s magnitude.
public enum PuffleyLoadStage: Int, CaseIterable, Sendable, Comparable {
    /// Nothing logged today. Smallest, lightest, content.
    case clear = 0
    /// Under a quarter of the day's limit.
    case light = 1
    /// Under half.
    case gathering = 2
    /// Under three quarters. The expression turns here.
    case heavy = 3
    /// Approaching the limit but not yet at it.
    case laden = 4
    /// At or past the day's limit. Largest and greyest.
    case full = 5

    /// Maps today's count against today's target.
    ///
    /// `target <= 0` can't produce a meaningful ratio, so it collapses to the
    /// endpoints: nothing logged reads `.clear`, anything logged reads `.full`.
    /// Negative counts are impossible from `TodayState` but clamp to `.clear`
    /// rather than trapping.
    public static func forCount(_ count: Int, target: Int) -> PuffleyLoadStage {
        guard count > 0 else { return .clear }
        guard target > 0 else { return .full }
        if count >= target { return .full }
        if 4 * count < target { return .light }       // < 25%
        if 2 * count < target { return .gathering }   // < 50%
        if 4 * count < 3 * target { return .heavy }   // < 75%
        return .laden                                 // < 100%
    }

    public static func < (lhs: PuffleyLoadStage, rhs: PuffleyLoadStage) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

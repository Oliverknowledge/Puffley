import Foundation

/// Display copy for the baseline-comparison card. **Formatting only — never
/// alters the calculated `percentBelow`.** Extreme values switch to friendlier
/// wording so a calm product never shows "about 815% above your starting point"
/// (a real reading at ~9x baseline), while normal percentages are unchanged.
///
/// Sign convention matches `BaselineComparison.percentBelow`: positive = below
/// the starting point (the hoped-for reduction), negative = above it.
public enum BaselineComparisonCopy {

    /// Rules (for a non-nil `percentBelow`; the nil/insufficient case is the
    /// card's own copy):
    /// - `0`            → "About the same as your starting point"
    /// - `1...90`       → "about N% below your starting point"
    /// - `> 90`         → "More than 90% fewer than baseline" (reduction nearing the 100% limit)
    /// - `-1...-500`    → "about N% above your starting point"
    /// - `< -500`       → "Over K× your baseline", K = |pct| / 100 (815 → 8, 620 → 6)
    public static func headline(forPercentBelow percentBelow: Int) -> String {
        if percentBelow == 0 { return "About the same as your starting point" }

        // Reduction side.
        if percentBelow > 90 { return "More than 90% fewer than baseline" }
        if percentBelow > 0 { return "about \(percentBelow)% below your starting point" }

        // Increase side (percentBelow < 0).
        let magnitude = -percentBelow
        if magnitude > 500 { return "Over \(magnitude / 100)× your baseline" }
        return "about \(magnitude)% above your starting point"
    }
}

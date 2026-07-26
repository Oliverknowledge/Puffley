import Foundation

/// The three preset taper speeds. `weeklyReductionRate` is the single
/// source of truth for the rate — it must never be hardwired as a literal
/// anywhere outside this file (see contract B1 and integration gate #4).
public enum TaperPace: String, CaseIterable, Sendable {
    case gentle, steady, faster

    public var weeklyReductionRate: Double {
        switch self {
        case .gentle: 0.05
        case .steady: 0.10
        case .faster: 0.15
        }
    }

    public var displayName: String {
        switch self {
        case .gentle: "Gentle"
        case .steady: "Steady"
        case .faster: "Faster"
        }
    }

    public var shortDescription: String {
        switch self {
        case .gentle: "A slow, comfortable taper."
        case .steady: "A balanced, even pace."
        case .faster: "A quicker reduction."
        }
    }

    /// Preselected on the Pace screen.
    public static let standard: TaperPace = .steady

    /// The pace a weekly percentage describes, or `nil` for a rate this app cannot run.
    ///
    /// The inverse of `weeklyReductionRate`, for reading a rate back off a clinician's
    /// plan. `nil` rather than a nearest match: a plan carrying 7% describes a taper
    /// Puffley has no way to express, and quietly rounding it to 5% or 10% would run a
    /// curve the clinician did not choose.
    public static func matching(percent: Int) -> TaperPace? {
        allCases.first { Int(($0.weeklyReductionRate * 100).rounded()) == percent }
    }
}

import Foundation

/// The outcome of validating the Baseline field's raw text.
public enum BaselineValidation: Equatable, Sendable {
    case empty
    case belowMinimum
    case aboveMaximum
    case valid(Int)

    public var isValid: Bool {
        if case .valid = self { return true }
        return false
    }

    /// Inline error text. `nil` when valid or empty — empty is the initial
    /// state, not an error, so it renders no message.
    public var message: String? {
        switch self {
        case .empty, .valid: nil
        case .belowMinimum: "Enter at least 1."
        case .aboveMaximum: "That's higher than we can plan for. Try 500 or fewer."
        }
    }
}

/// Validation for the Baseline field. `range` is the single source of
/// truth for the bound — the acceptance criteria and `EstimateHelper` both
/// key off it.
public enum BaselineRules {
    public static let range: ClosedRange<Int> = 1...500

    public static func validate(_ raw: String) -> BaselineValidation {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        // Non-numeric input (including decimals) has no dedicated case in
        // the contract's four-case enum; treating it as belowMinimum keeps
        // the field's error state honest ("enter a valid number ≥ 1")
        // without inventing an API the contract doesn't define.
        guard let value = Int(trimmed) else { return .belowMinimum }
        if value < range.lowerBound { return .belowMinimum }
        if value > range.upperBound { return .aboveMaximum }
        return .valid(value)
    }

    public static func clamp(_ value: Int) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

/// The Estimate helper: `timesPerDay × puffsPerTime → baseline`. Both
/// factors are bounded before multiplying, and the product is clamped
/// again into `BaselineRules.range` — 50 × 50 must land at 500, not 2500.
public enum EstimateHelper {
    public static let timesPerDayRange: ClosedRange<Int> = 1...50
    public static let puffsPerTimeRange: ClosedRange<Int> = 1...50

    public static func product(timesPerDay: Int, puffsPerTime: Int) -> Int {
        let times = min(max(timesPerDay, timesPerDayRange.lowerBound), timesPerDayRange.upperBound)
        let puffs = min(max(puffsPerTime, puffsPerTimeRange.lowerBound), puffsPerTimeRange.upperBound)
        return BaselineRules.clamp(times * puffs)
    }
}

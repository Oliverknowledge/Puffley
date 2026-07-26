import Foundation

/// The situational trigger behind a craving, extracted from the user's own words
/// (craving-understanding contract §1). `emotional` is added beyond the brief's
/// list — the examples (breakup, anxious, "worst day") require a distress bucket.
/// Closed set: decoding an unknown value fails → deterministic fallback.
public enum CravingTrigger: String, Codable, CaseIterable, Equatable, Sendable {
    case stress, emotional, social, boredom, habit, celebration, alcohol, work, unknown
}

/// How sure the trigger extraction is. Gates influence (contract §3, U3): only
/// `.high` may refine the Engine's move, and only via the Engine's own policy.
public enum TriggerConfidence: String, Codable, Equatable, Sendable {
    case low, medium, high
}

/// Where a stored trigger came from — honest analytics on Claude's actual
/// contribution. The deterministic fallback is `.onDevice`; no input is `.none`.
public enum TriggerSource: String, Codable, Equatable, Sendable {
    case claude, onDevice, none
}

/// Safety routing (contract §6, U4). `.crisis` suppresses ALL craving coaching and
/// routes to locale-appropriate resources.
public enum SafetyFlag: String, Codable, Equatable, Sendable {
    case none, crisis
}

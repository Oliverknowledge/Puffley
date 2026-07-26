import Foundation

/// How much the recommendation is grounded in THIS user's evidence
/// (craving-recommendation contract §2, M4 evidence-before-adaptive). Copy may
/// make a personalised claim only at `.established`.
public enum RecommendationConfidence: String, Codable, Equatable, Sendable {
    case defaulting   // below the evidence threshold — the safe default, no personal claim
    case emerging     // some evidence — a soft, true statement only
    case established  // a clear per-user winner — a personalised claim is honest
}

/// The facts behind a recommendation, for the copy layer (and, when the user
/// opts in, the Claude moment packet). The copy NEVER invents a number outside
/// these.
public struct RecommendationEvidence: Equatable, Sendable {
    public let windowLabel: String?   // "4–6 PM", or nil when not in a known window
    public let usedCount: Int         // times this kind was used in this context
    public let passedCount: Int       // of those, how many the user passed (`.resisted`)

    public init(windowLabel: String?, usedCount: Int, passedCount: Int) {
        self.windowLabel = windowLabel
        self.usedCount = usedCount
        self.passedCount = passedCount
    }
    public static let none = RecommendationEvidence(windowLabel: nil, usedCount: 0, passedCount: 0)
}

/// The Recovery Engine's single recommendation for a craving (contract §2). The
/// engine chooses `kind`; the deterministic copy layer words it. `.delay(5)` at
/// `.defaulting` is the always-safe fallback.
public struct InterventionRecommendation: Equatable, Sendable {
    public let kind: InterventionKind
    public let confidence: RecommendationConfidence
    public let evidence: RecommendationEvidence

    public init(kind: InterventionKind, confidence: RecommendationConfidence, evidence: RecommendationEvidence) {
        self.kind = kind
        self.confidence = confidence
        self.evidence = evidence
    }

    /// The always-safe default: a 5-minute delay, no personal claim.
    public static let safeDefault = InterventionRecommendation(
        kind: .delay(minutes: 5), confidence: .defaulting, evidence: .none)
}

import Foundation

/// The `/v1/understand` request (craving-understanding contract §2). Carries the
/// user's words + the Engine's current move + the aggregate facts already computed
/// — no id, no timestamp, no raw history (U7).
public struct UnderstandingRequest: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let userText: String
    public let recommendedMove: String
    public let allowedTriggers: [String]
    public let timeWindowLabel: String?
    public let typicalCravingSeconds: Int?
    public let recentPassRate: PassRateFacts?
    public let confidence: RecommendationConfidence

    public init(userText: String, context: UnderstandingContext,
                schemaVersion: Int = 1) {
        self.schemaVersion = schemaVersion
        self.userText = userText
        self.recommendedMove = context.recommendedMove
        self.allowedTriggers = CravingTrigger.allCases.map(\.rawValue)
        self.timeWindowLabel = context.timeWindowLabel
        self.typicalCravingSeconds = context.typicalCravingSeconds
        self.recentPassRate = context.recentPassRate
        self.confidence = context.confidence
    }
}

/// Claude's `/v1/understand` response. Decoding an unknown `trigger` /
/// `triggerConfidence` / `safetyFlag` enum value fails → deterministic fallback.
public struct UnderstandingResponse: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let message: String
    public let trigger: CravingTrigger
    public let triggerConfidence: TriggerConfidence
    public let safetyFlag: SafetyFlag

    public init(schemaVersion: Int = 1, message: String, trigger: CravingTrigger,
                triggerConfidence: TriggerConfidence, safetyFlag: SafetyFlag) {
        self.schemaVersion = schemaVersion
        self.message = message
        self.trigger = trigger
        self.triggerConfidence = triggerConfidence
        self.safetyFlag = safetyFlag
    }
}

public enum UnderstandingValidationError: Error, Equatable, Sendable {
    case schemaMismatch, emptyMessage, overLength, triggerNotAllowed
    case controlCharacters, causalClaim(String), diagnosis(String), prohibitedLanguage(String)
    case minutesMismatch
}

/// Fail-closed, in-app re-validation of a `/v1/understand` response (contract §4),
/// mirroring the server. OBSERVATIONAL only (U5): rejects causal claims about the
/// craving and clinical diagnosis, plus the shared prohibited-language scan.
public enum UnderstandingValidator {
    static let maxMessage = 240

    /// Causal claims about WHY the craving exists (U5).
    static let causalAboutCraving = [
        "more than the craving", "more than a craving", "not the craving", "isn't the craving",
        "not nicotine", "not the nicotine", "it's really about", "it is really about",
        "the reason you crave", "because you crave", "makes you crave", "making you crave",
        "this craving is about", "causing the craving", "caused the craving",
    ]
    /// Second-person clinical labelling (beyond the shared medical denylist).
    static let diagnosisTerms = [
        "you're depressed", "you are depressed", "you have depression",
        "you have anxiety", "anxiety disorder", "you're addicted", "you are addicted", "clinically",
    ]

    public static func validate(_ r: UnderstandingResponse,
                                against req: UnderstandingRequest) -> Result<UnderstandingResponse, UnderstandingValidationError> {
        guard r.schemaVersion == 1 else { return .failure(.schemaMismatch) }
        guard !r.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failure(.emptyMessage) }
        guard r.message.count <= maxMessage else { return .failure(.overLength) }
        guard req.allowedTriggers.contains(r.trigger.rawValue) else { return .failure(.triggerNotAllowed) }

        if r.message.unicodeScalars.contains(where: { $0 != "\n" && $0 != "\t" && $0.properties.generalCategory == .control }) {
            return .failure(.controlCharacters)
        }

        let lower = r.message.lowercased()
        if let hit = causalAboutCraving.first(where: { lower.contains($0) }) { return .failure(.causalClaim(hit)) }
        if let hit = diagnosisTerms.first(where: { lower.contains($0) }) { return .failure(.diagnosis(hit)) }
        if let v = ProhibitedLanguage.firstViolation(in: r.message) {
            ClaudeSafetyLog.record(surface: "understand", outcome: .rejected, violation: v, usedFallback: true)
            return .failure(.prohibitedLanguage(v.ruleID))
        }

        // Action-match: a stated delay length (digit form) must match the move.
        if let match = lower.range(of: #"(\d+)\s*minute"#, options: .regularExpression) {
            let digits = lower[match].prefix { $0.isNumber }
            let stated = Int(digits) ?? -1
            let move = req.recommendedMove
            let delay = move.hasPrefix("delay:") ? Int(move.dropFirst("delay:".count)) : nil
            if delay != stated { return .failure(.minutesMismatch) }
        }

        return .success(r)
    }
}

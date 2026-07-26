import Foundation

/// The facts an understanding request is allowed to see (craving-understanding
/// contract §2) — the Engine's current move plus the aggregate facts already
/// computed for the moment. No id, no timestamp, no raw history (U7).
public struct UnderstandingContext: Equatable, Sendable {
    public let recommendedMove: String          // e.g. "delay:5"
    public let timeWindowLabel: String?
    public let typicalCravingSeconds: Int?
    public let recentPassRate: PassRateFacts?
    public let confidence: RecommendationConfidence

    public init(recommendedMove: String, timeWindowLabel: String?, typicalCravingSeconds: Int?,
                recentPassRate: PassRateFacts?, confidence: RecommendationConfidence) {
        self.recommendedMove = recommendedMove
        self.timeWindowLabel = timeWindowLabel
        self.typicalCravingSeconds = typicalCravingSeconds
        self.recentPassRate = recentPassRate
        self.confidence = confidence
    }
}

/// What the understanding step produces: one grounding message plus the structured
/// signal (contract §1). The raw words are NOT part of this — they are dropped (U6).
public struct UnderstandingResult: Equatable, Sendable {
    public let message: String
    public let trigger: CravingTrigger
    public let confidence: TriggerConfidence
    public let source: TriggerSource
    public let safetyFlag: SafetyFlag

    public init(message: String, trigger: CravingTrigger, confidence: TriggerConfidence,
                source: TriggerSource, safetyFlag: SafetyFlag) {
        self.message = message
        self.trigger = trigger
        self.confidence = confidence
        self.source = source
        self.safetyFlag = safetyFlag
    }
}

/// "Understand these words in this context." The Claude conformance (added later)
/// calls the proxy and re-validates; the on-device conformance is the fail-closed
/// fallback and the always-available offline path.
public protocol UnderstandingProvider: Sendable {
    func understand(text: String, context: UnderstandingContext) async -> UnderstandingResult
}

/// Deterministic, entirely on-device understanding (contract §10). Classifies the
/// trigger by keyword (capped at `.medium`, so it can never refine the move) and
/// composes a generic, observational reflection. Never sends anything anywhere.
public struct OnDeviceUnderstandingProvider: UnderstandingProvider {
    private let clinicalQuestions: ClinicalQuestionStore

    public init(clinicalQuestions: ClinicalQuestionStore = DefaultClinicalQuestionStore.shared) {
        self.clinicalQuestions = clinicalQuestions
    }

    public func understand(text: String, context: UnderstandingContext) async -> UnderstandingResult {
        // Defence in depth: the crisis net also runs here, in case a caller reaches
        // the provider without screening first.
        if CrisisScreener.isCrisis(text) {
            return UnderstandingResult(message: "", trigger: .unknown, confidence: .low,
                                       source: .onDevice, safetyFlag: .crisis)
        }
        // Crisis first, always — someone can ask about their medication *and* be in
        // crisis, and the crisis is the thing that matters. Only then the medication
        // boundary: refuse, explain, save (never a partial answer).
        if MedicationScreener.isClinicalQuestion(text) {
            return MedicationBoundary.result(for: text, store: clinicalQuestions)
        }
        let (trigger, confidence) = OnDeviceTriggerClassifier.classify(text)
        return UnderstandingResult(message: UnderstandingCopy.reflection(for: trigger),
                                   trigger: trigger, confidence: confidence,
                                   source: .onDevice, safetyFlag: .none)
    }
}

/// Deterministic, denylist-safe reflection copy (contract §4, U5). OBSERVATIONAL
/// only — it reflects the kind of context the user described and hands off to the
/// next few minutes; it NEVER asserts *why* the craving exists (no causal claim),
/// never predicts, never diagnoses, never shames.
public enum UnderstandingCopy {
    public static func reflection(for trigger: CravingTrigger) -> String {
        switch trigger {
        case .stress:
            return "It sounds like there's a lot of pressure on you right now. You don't have to solve all of it — just the next few minutes."
        case .emotional:
            return "It sounds like you're carrying something heavy right now. Be gentle with yourself — just the next few minutes."
        case .social:
            return "It sounds like the people around you are part of this moment. You don't have to match them — just the next few minutes."
        case .boredom:
            return "It sounds like you're restless and looking for something to do. Let's give the next few minutes a small shape."
        case .habit:
            return "It sounds like this is a familiar moment in your day. You don't have to follow it — just the next few minutes."
        case .celebration:
            return "It sounds like there's something to mark right now. You can still be part of it — take the next few minutes first."
        case .alcohol:
            return "It sounds like you're having a drink. Nothing to decide right now — just the next few minutes."
        case .work:
            return "It sounds like work is weighing on you right now. You don't have to fix it this second — just the next few minutes."
        case .unknown:
            return "Thanks for telling me. You don't have to decide anything right now — just the next few minutes."
        }
    }
}

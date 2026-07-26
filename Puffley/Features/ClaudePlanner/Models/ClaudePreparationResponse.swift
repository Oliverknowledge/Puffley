import Foundation

/// Claude's strict, structured reply (claude-planner-api-contract §2). Decoded
/// from JSON only; any decode failure (unknown enum, missing field, wrong type)
/// is treated as a failure and falls back to the deterministic offer (§8). No
/// executable value is ever parsed from free-form prose — the delay, offset, and
/// action ids are typed fields, validated against the packet (§3).
public struct ClaudePreparationResponse: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let patternSummary: String
    public let planSummary: String
    public let suggestedPreparationOffsetMinutes: Int
    public let suggestedDelayMinutes: Int
    public let replacementActionID: String
    public let environmentalActionID: String?
    public let copingStatement: String
    public let evidenceReferences: [EvidenceReference]
    public let limitations: [String]

    public init(schemaVersion: Int, patternSummary: String, planSummary: String,
                suggestedPreparationOffsetMinutes: Int, suggestedDelayMinutes: Int,
                replacementActionID: String, environmentalActionID: String?,
                copingStatement: String, evidenceReferences: [EvidenceReference], limitations: [String]) {
        self.schemaVersion = schemaVersion
        self.patternSummary = patternSummary
        self.planSummary = planSummary
        self.suggestedPreparationOffsetMinutes = suggestedPreparationOffsetMinutes
        self.suggestedDelayMinutes = suggestedDelayMinutes
        self.replacementActionID = replacementActionID
        self.environmentalActionID = environmentalActionID
        self.copingStatement = copingStatement
        self.evidenceReferences = evidenceReferences
        self.limitations = limitations
    }
}

/// Links a generated statement to the exact packet fact that backs it
/// (contract §2). Every factual sentence must cite one; the validator rejects an
/// empty set and any citation of a comparison the app didn't supply (§3.6).
public struct EvidenceReference: Codable, Equatable, Sendable {
    public let field: EvidenceField
    public let claim: String
    public init(field: EvidenceField, claim: String) { self.field = field; self.claim = claim }
}

/// The packet facts a statement may cite. Decoded as an enum, so an unknown key
/// fails JSON decoding and routes to the fallback rather than being trusted.
public enum EvidenceField: String, Codable, Sendable {
    case timeWindow, totalRiskEvents, topBucketCount, runnerUpBucketCount,
         observationDays, distinctTopBucketDays, confidence, loggingConsistency, preparednessComparison
}

import Foundation

/// The ONLY data the app sends to the proxy (claude-planner-api-contract §1):
/// summarised, already-derived facts from the deterministic `RecoveryEngine`.
/// No raw SwiftData models, no individual timestamps, no names, no unrelated
/// health data — enforced by construction (`PreparationEvidenceBuilder`) and by
/// test (`PacketPrivacyTests`).
public struct PreparationEvidencePacket: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let timeWindowLabel: String
    public let startHourLocal: Int
    public let endHourLocal: Int
    public let totalRiskEvents: Int
    public let topBucketCount: Int
    public let runnerUpBucketCount: Int
    public let observationDays: Int
    public let distinctTopBucketDays: Int
    public let confidence: EvidenceConfidence
    public let loggingConsistency: LoggingConsistencyLabel
    public let currentDelayOptionsMinutes: [Int]
    public let selectedDefaultDelayMinutes: Int
    public let allowedReplacementActions: [AllowedAction]
    public let allowedEnvironmentalActions: [AllowedAction]
    public let preparednessComparison: PreparednessFacts?

    public init(schemaVersion: Int, timeWindowLabel: String, startHourLocal: Int, endHourLocal: Int,
                totalRiskEvents: Int, topBucketCount: Int, runnerUpBucketCount: Int,
                observationDays: Int, distinctTopBucketDays: Int, confidence: EvidenceConfidence,
                loggingConsistency: LoggingConsistencyLabel, currentDelayOptionsMinutes: [Int],
                selectedDefaultDelayMinutes: Int, allowedReplacementActions: [AllowedAction],
                allowedEnvironmentalActions: [AllowedAction], preparednessComparison: PreparednessFacts?) {
        self.schemaVersion = schemaVersion
        self.timeWindowLabel = timeWindowLabel
        self.startHourLocal = startHourLocal
        self.endHourLocal = endHourLocal
        self.totalRiskEvents = totalRiskEvents
        self.topBucketCount = topBucketCount
        self.runnerUpBucketCount = runnerUpBucketCount
        self.observationDays = observationDays
        self.distinctTopBucketDays = distinctTopBucketDays
        self.confidence = confidence
        self.loggingConsistency = loggingConsistency
        self.currentDelayOptionsMinutes = currentDelayOptionsMinutes
        self.selectedDefaultDelayMinutes = selectedDefaultDelayMinutes
        self.allowedReplacementActions = allowedReplacementActions
        self.allowedEnvironmentalActions = allowedEnvironmentalActions
        self.preparednessComparison = preparednessComparison
    }
}

/// An action Claude is permitted to pick, by stable `id` (contract §4). The
/// label travels so the proxy prompt can name it without the app leaking
/// anything else.
public struct AllowedAction: Codable, Equatable, Sendable {
    public let id: String
    public let label: String
    public init(id: String, label: String) { self.id = id; self.label = label }
}

public enum EvidenceConfidence: String, Codable, Sendable { case tentative, established }
public enum LoggingConsistencyLabel: String, Codable, Sendable { case stable, unstable, unknown }

/// Descriptive prepared-vs-unprepared counts (contract §1). Sent ONLY when the
/// comparison is valid AND logging is stable — never framed as cause/effect.
public struct PreparednessFacts: Codable, Equatable, Sendable {
    public let preparedResisted: Int
    public let preparedTotal: Int
    public let unpreparedResisted: Int
    public let unpreparedTotal: Int
    public init(preparedResisted: Int, preparedTotal: Int, unpreparedResisted: Int, unpreparedTotal: Int) {
        self.preparedResisted = preparedResisted
        self.preparedTotal = preparedTotal
        self.unpreparedResisted = unpreparedResisted
        self.unpreparedTotal = unpreparedTotal
    }
}

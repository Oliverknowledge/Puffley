import Foundation
import XCTest
@testable import Puffley

/// Deterministic builders for the Claude preparation-planner domain tests
/// (claude-planner-api-contract §1–§5). Nothing reads `Date()`; every value is
/// literal or derived, mirroring `RecoveryFixtures` / `CravingMetricsTests`.
enum CP {

    // MARK: - Recovery-side inputs (drive PreparationEvidenceBuilder)

    /// A defensible 4–6 PM risk window: c1 = 24 events across 9 distinct days,
    /// runner-up 11. Numbers are order-of-tens (contract §10) and internally
    /// consistent (runnerUp < eventCount, distinctDays <= eventCount).
    static let defaultWindow = RiskWindow(startHour: 16, endHour: 18,
                                          eventCount: 24, distinctDays: 9, runnerUpCount: 11)

    static let defaultEvidence = InsightEvidence(totalEvents: 61, observationSpanDays: 21,
                                                 loggedDays: 14,
                                                 bucketCounts: Array(repeating: 0, count: 12),
                                                 bucketHours: 2)

    static let defaultComparison = PreparednessComparison(preparedResisted: 7, preparedTotal: 9,
                                                          unpreparedResisted: 4, unpreparedTotal: 12)

    static func insight(window: RiskWindow? = defaultWindow,
                        confidence: InsightConfidence = .established,
                        logging: LoggingConsistency = .stable,
                        comparison: PreparednessComparison? = nil,
                        dataState: DataState = .sufficient,
                        evidence: InsightEvidence = defaultEvidence) -> RecoveryInsight {
        RecoveryInsight(riskWindow: window, confidence: confidence, loggingConsistency: logging,
                        dataState: dataState, comparison: comparison, evidence: evidence)
    }

    // MARK: - Packet (drive ClaudeResponseValidator / fixtures directly)

    static func packet(delayOptions: [Int] = [2, 5, 10, 15],
                       defaultDelay: Int = 5,
                       replacement: [AllowedAction] = ClaudeActionCatalog.replacement,
                       environmental: [AllowedAction] = ClaudeActionCatalog.environmental,
                       comparison: PreparednessFacts? = nil,
                       confidence: EvidenceConfidence = .established,
                       logging: LoggingConsistencyLabel = .stable,
                       timeWindowLabel: String = "4–6 PM",
                       startHour: Int = 16, endHour: Int = 18,
                       totalRiskEvents: Int = 61, topBucketCount: Int = 24,
                       runnerUpBucketCount: Int = 11, observationDays: Int = 21,
                       distinctTopBucketDays: Int = 9) -> PreparationEvidencePacket {
        PreparationEvidencePacket(
            schemaVersion: ClaudeSchema.request,
            timeWindowLabel: timeWindowLabel,
            startHourLocal: startHour, endHourLocal: endHour,
            totalRiskEvents: totalRiskEvents, topBucketCount: topBucketCount,
            runnerUpBucketCount: runnerUpBucketCount, observationDays: observationDays,
            distinctTopBucketDays: distinctTopBucketDays,
            confidence: confidence, loggingConsistency: logging,
            currentDelayOptionsMinutes: delayOptions, selectedDefaultDelayMinutes: defaultDelay,
            allowedReplacementActions: replacement, allowedEnvironmentalActions: environmental,
            preparednessComparison: comparison)
    }

    static let comparisonFacts = PreparednessFacts(preparedResisted: 7, preparedTotal: 9,
                                                   unpreparedResisted: 4, unpreparedTotal: 12)

    // MARK: - Response (a clean, contract-valid baseline)

    static func response(schemaVersion: Int = ClaudeSchema.response,
                         patternSummary: String = "You logged more events in this window than in others.",
                         planSummary: String = "Start a short delay before the window and have a cold drink first.",
                         offset: Int = 10, delay: Int = 5,
                         replacementID: String = "cold-drink",
                         environmentalID: String? = "move-vape",
                         coping: String = "This feeling will pass; you can wait it out.",
                         refs: [EvidenceReference] = [EvidenceReference(field: .timeWindow,
                                                                        claim: "Your busiest window is 4–6 PM.")],
                         limitations: [String] = ["Puffley describes what you logged, not why."]) -> ClaudePreparationResponse {
        ClaudePreparationResponse(
            schemaVersion: schemaVersion, patternSummary: patternSummary, planSummary: planSummary,
            suggestedPreparationOffsetMinutes: offset, suggestedDelayMinutes: delay,
            replacementActionID: replacementID, environmentalActionID: environmentalID,
            copingStatement: coping, evidenceReferences: refs, limitations: limitations)
    }

    // MARK: - Validator assertion helpers

    static func assertRejected(_ r: ClaudePreparationResponse, _ p: PreparationEvidencePacket,
                               _ expected: ClaudeValidationError,
                               _ message: String = "",
                               file: StaticString = #filePath, line: UInt = #line) {
        switch ClaudeResponseValidator.validate(r, against: p) {
        case .success:
            XCTFail("expected rejection \(expected) but validation succeeded. \(message)", file: file, line: line)
        case .failure(let e):
            XCTAssertEqual(e, expected, message, file: file, line: line)
        }
    }

    static func assertAccepted(_ r: ClaudePreparationResponse, _ p: PreparationEvidencePacket,
                               _ message: String = "",
                               file: StaticString = #filePath, line: UInt = #line) {
        switch ClaudeResponseValidator.validate(r, against: p) {
        case .success:
            break
        case .failure(let e):
            XCTFail("expected acceptance but validation failed with \(e). \(message)", file: file, line: line)
        }
    }
}

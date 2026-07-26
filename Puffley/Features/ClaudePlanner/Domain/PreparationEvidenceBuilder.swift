import Foundation

/// Builds the `PreparationEvidencePacket` from the frozen `RecoveryInsight`
/// (claude-planner-api-contract §1). A pure mapping of already-derived facts —
/// it copies NO timestamps, NO names, NO raw records. Refuses to build (returns
/// `nil`) unless a qualifying risk window exists, so the app never asks Claude
/// to narrate insufficient evidence (§9 entry rule).
public enum PreparationEvidenceBuilder {

    public static func packet(from insight: RecoveryInsight,
                              delayOptions: [DelayDuration] = DelayDuration.allCases,
                              defaultDelay: DelayDuration) -> PreparationEvidencePacket? {
        guard let window = insight.riskWindow, insight.confidence != .insufficient else { return nil }

        let confidence: EvidenceConfidence = insight.confidence == .established ? .established : .tentative
        let logging: LoggingConsistencyLabel = switch insight.loggingConsistency {
        case .stable: .stable
        case .unstable: .unstable
        case .unknown: .unknown
        }

        // Comparison travels ONLY when valid AND logging is stable (§1) — an
        // unstable- OR unknown-logging comparison must never leave the device as
        // evidence (hard privacy/data-minimisation boundary, enforced here rather
        // than relying on the engine's upstream gating).
        let comparison: PreparednessFacts? = {
            guard insight.loggingConsistency == .stable, let c = insight.comparison else { return nil }
            return PreparednessFacts(preparedResisted: c.preparedResisted, preparedTotal: c.preparedTotal,
                                     unpreparedResisted: c.unpreparedResisted, unpreparedTotal: c.unpreparedTotal)
        }()

        return PreparationEvidencePacket(
            schemaVersion: ClaudeSchema.request,
            timeWindowLabel: ClaudeWindowText.label(startHour: window.startHour, endHour: window.endHour),
            startHourLocal: window.startHour,
            endHourLocal: window.endHour,
            totalRiskEvents: insight.evidence.totalEvents,
            topBucketCount: window.eventCount,
            runnerUpBucketCount: window.runnerUpCount,
            observationDays: insight.evidence.observationSpanDays,
            distinctTopBucketDays: window.distinctDays,
            confidence: confidence,
            loggingConsistency: logging,
            currentDelayOptionsMinutes: delayOptions.map(\.minutes),
            selectedDefaultDelayMinutes: defaultDelay.minutes,
            allowedReplacementActions: ClaudeActionCatalog.replacement,
            allowedEnvironmentalActions: ClaudeActionCatalog.environmental,
            preparednessComparison: comparison)
    }
}

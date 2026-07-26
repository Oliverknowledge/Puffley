import Foundation

/// Bridges a completed agent-initiated pause into a closed-loop `EpisodeSummary`,
/// so the outcome flows into `RecoveryLearning` and the shared model. Pure and
/// testable — the router calls it on pause finish; a debug route calls it with a
/// fixture outcome to exercise the same recording + presentation path.
public enum AgentEpisodeBuilder {

    /// Map the craving's terminal outcome to the loop's outcome vocabulary.
    public static func outcomeString(_ outcome: CravingOutcome?) -> String? {
        switch outcome {
        case .resisted: "passed"
        case .gaveIn: "vaped"
        case nil: nil
        }
    }

    public static func episode(from record: AgentAuditRecord,
                               cravingOutcome: CravingOutcome?,
                               descriptor: String? = nil,
                               now: Date = Date(),
                               calendar: Calendar = .current) -> EpisodeSummary {
        EpisodeSummary(
            sensedSignal: record.signal.rawValue,
            placeLabel: record.placeLabel,
            localHour: calendar.component(.hour, from: now),
            source: record.source.rawValue,
            interpretation: record.reason,
            proposedActionID: record.actionID.rawValue,
            accepted: true,
            outcome: outcomeString(cravingOutcome),
            learningApplied: "",
            occurredAt: now,
            descriptor: descriptor)
    }

    /// The categorical "kind of moment" the agent reasons across — sourced from the
    /// craving's OWN extracted trigger (craving-understanding), so cluster reasoning
    /// runs on real accumulated data, not seeded labels. `.unknown`/absent → nil, so
    /// an uncertain moment never forms a spurious cluster.
    public static func descriptor(for trigger: CravingTrigger?) -> String? {
        guard let trigger, trigger != .unknown else { return nil }
        return trigger.rawValue
    }
}

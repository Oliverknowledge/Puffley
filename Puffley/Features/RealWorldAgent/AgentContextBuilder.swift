import Foundation

/// Derives the coarse `RiskContext` + evidence catalogue for one real-world signal
/// from the shared recovery state — entirely on-device. This is the privacy seam:
/// it reduces the person's own episodes to categorical descriptors and bucketed
/// time before anything is handed to the Claude client. Pure and synchronous so
/// the reduction is unit-testable.
public enum AgentContextBuilder {

    /// Build `(context, evidence)` for `signal` at `placeLabel`. Only resolved
    /// episodes in the same place become evidence; `todayDescriptor` is taken from
    /// the most recent such episode (the window's recent tendency), so Claude
    /// compares "today" against the person's own clusters.
    public static func build(signal: RiskSignal,
                             placeLabel: String,
                             preparation: PreparationStatus,
                             preparedMinutes: Int?,
                             state: PersonalRecoveryState,
                             todayFactorOverride: String? = nil,
                             now: Date = Date(),
                             calendar: Calendar = .current) -> (RiskContext, [AgentEvidenceItem]) {

        let inContext = state.recentEpisodes
            .filter { $0.placeLabel == placeLabel }
            .sorted { $0.occurredAt > $1.occurredAt }

        var evidence: [AgentEvidenceItem] = []
        var resisted = 0
        var lapsed = 0
        for ep in inContext {
            guard let outcome = mapOutcome(ep.outcome) else { continue }
            if outcome == "resisted" { resisted += 1 } else if outcome == "lapsed" { lapsed += 1 }
            evidence.append(AgentEvidenceItem(
                id: ep.id.uuidString,
                descriptor: ep.descriptor ?? "unspecified",
                outcome: outcome,
                hourBucket: hourBucket(ep.localHour),
                weekdayKind: weekdayKind(ep.occurredAt, calendar: calendar)))
        }

        let comps = calendar.dateComponents([.hour, .weekday], from: now)
        // The user's own "what's different today?" answer (Minimum Question Policy)
        // wins when present — one tap changes how Claude reads today.
        let todayDescriptor = todayFactorOverride ?? (inContext.first?.descriptor ?? "")

        let context = RiskContext(
            signal: signal,
            placeLabel: placeLabel,
            localHour: comps.hour ?? 0,
            weekday: comps.weekday ?? 1,
            priorCravingsInContext: evidence.count,
            preparation: preparation,
            preparedDelayMinutes: preparedMinutes,
            recentResisted: resisted,
            recentLapsed: lapsed,
            firedAt: now,
            evidenceIDs: evidence.map(\.id),
            todayDescriptor: todayDescriptor)

        return (context, evidence)
    }

    /// Episode outcome → evidence outcome. Only resolved outcomes count as evidence.
    static func mapOutcome(_ outcome: String?) -> String? {
        switch outcome {
        case "passed", "resisted": return "resisted"
        case "vaped", "lapsed": return "lapsed"
        default: return nil
        }
    }

    static func hourBucket(_ hour: Int) -> String {
        switch hour {
        case 0...5: return "night"
        case 6...10: return "morning"
        case 11...13: return "midday"
        case 14...17: return "lateAfternoon"
        case 18...21: return "evening"
        default: return "night"
        }
    }

    static func weekdayKind(_ date: Date, calendar: Calendar = .current) -> String {
        let wd = calendar.component(.weekday, from: date)
        return (wd == 1 || wd == 7) ? "weekend" : "weekday"
    }
}

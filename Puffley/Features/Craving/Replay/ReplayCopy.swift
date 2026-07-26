import Foundation

/// Deterministic, observational, denylist-safe copy for Craving Replay
/// (craving-replay contract §2/§4/§8). Never causal (P-R2): only "may have started
/// building" / "your records suggest" / "the earliest recorded signal was" / "one
/// possible earlier intervention point is". The UI invents no strings — every label,
/// sentence, hedge, and header comes from here.
public enum ReplayCopy {

    // MARK: - Labels (used in app-recorded sentences AND in the `/v1/replay` request)

    /// The situational context, worded for a sentence ("a work-related moment").
    public static func contextLabel(for trigger: CravingTrigger) -> String {
        switch trigger {
        case .work:        return "a work-related"
        case .stress:      return "a stressful"
        case .emotional:   return "an emotionally heavy"
        case .social:      return "a social"
        case .boredom:     return "a restless"
        case .habit:       return "a familiar-routine"
        case .celebration: return "a celebratory"
        case .alcohol:     return "a moment with a drink"
        case .unknown:     return "an unlabelled"
        }
    }

    /// The move the person used ("a five-minute pause", "holding steady", "a short walk").
    public static func interventionLabel(for kind: InterventionKind, tinyActions: [TinyAction]) -> String {
        switch kind {
        case .delay(let minutes): return "a \(minutes)-minute pause"
        case .hold:               return "holding steady"
        case .tinyAction(let id):
            let label = tinyActions.first { $0.id == id }?.label
            return label.map { $0.lowercased() } ?? "a small action"
        }
    }

    /// A NON-shaming outcome phrase (P-R5). Used in the request `outcomeLabel` and the
    /// app-recorded outcome event.
    public static func outcomeLabel(for outcome: CravingOutcome) -> String {
        switch outcome {
        case .resisted: return "the craving passed"
        case .gaveIn:   return "you recorded a vape"
        }
    }

    // MARK: - App-recorded event sentences (contract §4)

    public static func contextSentence(for trigger: CravingTrigger) -> String {
        "You noted this was \(contextLabel(for: trigger)) moment."
    }
    public static let cravingStartedSentence = "A craving started."
    public static func interventionSentence(for kind: InterventionKind, tinyActions: [TinyAction]) -> String {
        "You started \(interventionLabel(for: kind, tinyActions: tinyActions))."
    }
    public static func outcomeSentence(for outcome: CravingOutcome) -> String {
        switch outcome {
        case .resisted: return "You recorded that the craving passed."
        case .gaveIn:   return "You recorded a vape. That's information, not a verdict."
        }
    }

    // MARK: - Observation & earlier point (deterministic fallback, contract §4)

    /// The cautious deterministic "What Puffley noticed" — only when a context exists.
    public static func deterministicObservation(hasContext: Bool) -> String? {
        guard hasContext else { return nil }
        return "The craving may have started building before you opened Puffley."
    }

    /// Earlier-point label from the context (contract §4/§7).
    public static func earlierPointLabel(for trigger: CravingTrigger) -> String {
        switch trigger {
        case .work:        return "As work winds down"
        case .stress:      return "As the pressure builds"
        case .emotional:   return "As the feeling arrives"
        case .social:      return "Ahead of social moments"
        case .boredom:     return "When the restlessness starts"
        case .habit:       return "Before the usual routine"
        case .celebration: return "Ahead of the celebration"
        case .alcohol:     return "Before the first drink"
        case .unknown:     return "A little earlier"
        }
    }
    public static let earlierPointContextReason = "This was the earliest supported context in your records."
    public static func earlierPointTimeReason(timeLabel: String) -> String {
        "The earliest recorded signal was around \(timeLabel)."
    }
    public static let earlierPointTimeLabel = "A little earlier"

    // MARK: - Empty / sparse state (contract §7/§8)

    public static let insufficientLine = "There isn't enough detail to reconstruct this moment yet."
    public static let insufficientDetail = "Replay works best right after a craving, when you've told Puffley a little about the moment."

    // MARK: - Screen chrome & provenance display (contract §8)

    public static let title = "Replay this moment"
    public static let noticedHeader = "What Puffley noticed"
    public static let earlierPointAction = "Prepare earlier next time"
    public static let disclaimer = "This is a reconstruction from your own records — not a claim about what caused the craving."

    /// The visible provenance tag for an event's source (facts vs interpretation, §8).
    public static func provenanceTag(for source: ReplayEventSource) -> String {
        switch source {
        case .appRecorded:         return "Recorded by Puffley"
        case .userReported:        return "You said"
        case .claudeInterpretation: return "Puffley's read"
        }
    }

    /// A time-of-day label from a date, e.g. "around 5 PM" (used for `timeLabel`).
    public static func timeLabel(for date: Date, calendar: Calendar = .current) -> String {
        let hour = calendar.component(.hour, from: date)
        let display = hour % 12 == 0 ? 12 : hour % 12
        let suffix = hour < 12 ? "AM" : "PM"
        return "around \(display) \(suffix)"
    }
}

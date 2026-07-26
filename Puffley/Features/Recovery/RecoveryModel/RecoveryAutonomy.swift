import Foundation

/// Progressive autonomy — the layer that lets Puffley *earn responsibility* and the
/// user gain freedom. It sits ABOVE the Recovery Engine and Claude: it changes only
/// how much Puffley asks vs. does, never what the deterministic engine is allowed to
/// execute. Confidence is derived from real evidence, never asserted — and it falls
/// when life changes, so Puffley becomes curious again instead of faking certainty.
public enum AutonomyStage: String, Sendable, Codable, Equatable {
    /// Low confidence — Puffley asks and explains; nothing is automated.
    case learning
    /// Medium — Puffley proposes and asks for one-tap confirmation.
    case assisted
    /// High + consistent — Puffley prepares automatically; the surface shrinks.
    case trusted
    /// A once-settled context has shifted — Puffley drops its confidence and asks
    /// one simple question instead of pretending.
    case adaptive
}

/// A deterministic, honest read of how much Puffley has earned in one context.
public struct AutonomyAssessment: Equatable, Sendable {
    public let stage: AutonomyStage
    /// 0–100, derived from evidence coverage × consistency. Surfaced only when it
    /// genuinely helps the person; it exists mainly to change behaviour.
    public let confidencePercent: Int
    public let contextLabel: String
    public let episodeCount: Int

    public init(stage: AutonomyStage, confidencePercent: Int, contextLabel: String, episodeCount: Int) {
        self.stage = stage
        self.confidencePercent = confidencePercent
        self.contextLabel = contextLabel
        self.episodeCount = episodeCount
    }
}

/// Pure, synchronous, unit-testable. Confidence = how much consistent, recent
/// evidence exists in a context; a recent outcome that breaks an otherwise settled
/// pattern drops the stage to `adaptive` (curiosity), never silently overriding it.
public enum RecoveryAutonomy {

    public struct Thresholds: Sendable {
        public var trustedMinEpisodes = 5
        public var trustedMinConsistency = 0.7   // fraction agreeing with the dominant outcome
        public var assistedMinEpisodes = 3
        public var stalenessDays = 21            // older-than-this evidence stops counting as current
        public var fullCoverageEpisodes = 6      // where coverage saturates at 1.0
        public init() {}
    }

    /// Assess one context from its resolved episodes (place-scoped by the caller or
    /// here). Only `passed`/`vaped` count; unresolved moments don't move confidence.
    public static func assess(contextLabel: String,
                              episodes: [EpisodeSummary],
                              now: Date = Date(),
                              thresholds: Thresholds = Thresholds(),
                              calendar: Calendar = .current) -> AutonomyAssessment {
        let resolved = episodes
            .filter { $0.outcome == "passed" || $0.outcome == "vaped" }
            .sorted { $0.occurredAt > $1.occurredAt }   // most recent first

        let n = resolved.count
        guard n > 0 else {
            return AutonomyAssessment(stage: .learning, confidencePercent: 0,
                                      contextLabel: contextLabel, episodeCount: 0)
        }

        let passes = resolved.filter { $0.outcome == "passed" }.count
        let lapses = n - passes
        let dominantPassed = passes >= lapses
        let dominantCount = max(passes, lapses)
        let consistency = Double(dominantCount) / Double(n)

        // Recency: evidence must be current to grant autonomy.
        let mostRecent = resolved.first!.occurredAt
        let daysSince = calendar.dateComponents([.day], from: mostRecent, to: now).day ?? 0
        let isCurrent = daysSince <= thresholds.stalenessDays

        // Break detection: an established context whose latest outcome contradicts a
        // previously strong pattern → become curious again.
        let brokePattern = detectBreak(resolved: resolved, dominantPassed: dominantPassed,
                                       thresholds: thresholds)

        let coverage = min(1.0, Double(n) / Double(thresholds.fullCoverageEpisodes))
        let rawConfidence = Int((consistency * coverage * 100).rounded())

        let stage: AutonomyStage
        let confidence: Int
        if brokePattern {
            stage = .adaptive
            confidence = min(50, rawConfidence)   // curiosity: never claim high certainty
        } else if isCurrent && n >= thresholds.trustedMinEpisodes && consistency >= thresholds.trustedMinConsistency {
            stage = .trusted
            confidence = max(75, rawConfidence)
        } else if n >= thresholds.assistedMinEpisodes {
            stage = .assisted
            confidence = max(45, min(70, rawConfidence))
        } else {
            stage = .learning
            confidence = min(40, rawConfidence)
        }

        return AutonomyAssessment(stage: stage, confidencePercent: confidence,
                                  contextLabel: contextLabel, episodeCount: n)
    }

    /// A break = the context was settled (the earlier majority strongly agreed) but
    /// the most recent outcome went the other way. Needs enough history to have been
    /// "settled" in the first place, so a single early lapse doesn't trigger it.
    private static func detectBreak(resolved: [EpisodeSummary],
                                    dominantPassed: Bool,
                                    thresholds: Thresholds) -> Bool {
        guard resolved.count >= thresholds.trustedMinEpisodes else { return false }
        let latest = resolved.first!
        let latestPassed = latest.outcome == "passed"
        // Latest contradicts the overall dominant outcome...
        guard latestPassed != dominantPassed else { return false }
        // ...and the PRIOR history (excluding the latest) was strongly settled.
        let prior = Array(resolved.dropFirst())
        let priorPasses = prior.filter { $0.outcome == "passed" }.count
        let priorDominant = max(priorPasses, prior.count - priorPasses)
        let priorConsistency = Double(priorDominant) / Double(prior.count)
        return priorConsistency >= 0.8
    }
}

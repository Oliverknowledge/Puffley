import Foundation

/// The frozen policy that decides whether a LEARNED high-risk context may take
/// precedence for the pre-arm. A confidence label alone is never enough: a plan
/// change needs enough distinct evidence across distinct days, recency, complete
/// provenance, no strong contradiction, a stable window, and hysteresis against
/// oscillation. Keeping this deterministic and separate from Claude is the safety
/// guarantee — Claude can propose, but only this lets a plan actually move.
public enum PlanUpdateEligibility {

    public struct Thresholds: Equatable, Sendable {
        public var minDistinctEpisodes: Int
        public var minDistinctDays: Int
        public var recencyDays: Int
        public var cooldown: TimeInterval
        public var maxTimingShiftHours: Int
        public var maxWindowSpreadHours: Int

        public init(minDistinctEpisodes: Int = 3, minDistinctDays: Int = 2, recencyDays: Int = 21,
                    cooldown: TimeInterval = 3 * 86_400, maxTimingShiftHours: Int = 3,
                    maxWindowSpreadHours: Int = 6) {
            self.minDistinctEpisodes = minDistinctEpisodes; self.minDistinctDays = minDistinctDays
            self.recencyDays = recencyDays; self.cooldown = cooldown
            self.maxTimingShiftHours = maxTimingShiftHours; self.maxWindowSpreadHours = maxWindowSpreadHours
        }
        public static let `default` = Thresholds()
    }

    public enum Ineligibility: String, Error, Equatable, Sendable {
        case tooFewEpisodes, tooFewDistinctDays, stale, incompleteProvenance,
             strongContradiction, unstableWindow, onCooldown
    }

    /// Whether `context`'s window may become the pre-arm plan, given the shared state.
    public static func evaluate(context: HighRiskContext, state: PersonalRecoveryState,
                                thresholds: Thresholds = .default, now: Date = Date(),
                                calendar: Calendar = .current) -> Result<Void, Ineligibility> {
        let episodes = state.episodes(inContext: context.placeLabel)

        guard episodes.count >= thresholds.minDistinctEpisodes else { return .failure(.tooFewEpisodes) }
        guard state.distinctDays(inContext: context.placeLabel, calendar: calendar) >= thresholds.minDistinctDays
        else { return .failure(.tooFewDistinctDays) }

        // Recency — the pattern must be current, not a stale burst.
        guard let mostRecent = state.mostRecentEpisodeDate(inContext: context.placeLabel) else {
            return .failure(.tooFewEpisodes)
        }
        let daysSince = calendar.dateComponents([.day], from: mostRecent, to: now).day ?? Int.max
        guard daysSince <= thresholds.recencyDays else { return .failure(.stale) }

        // Provenance — every cited evidence ID must exist in the model.
        guard !context.supportingEvidenceIDs.isEmpty,
              Set(context.supportingEvidenceIDs).isSubset(of: state.knownEvidenceIDs)
        else { return .failure(.incompleteProvenance) }

        // Contradiction — if the context lapses as often as it holds, don't override.
        let lapses = episodes.filter { $0.outcome == "vaped" }.count
        guard lapses * 2 <= episodes.count else { return .failure(.strongContradiction) }

        // Stability — the episodes' hours must cluster, or the "window" is noise.
        let hours = episodes.map(\.localHour)
        if let lo = hours.min(), let hi = hours.max(), hi - lo > thresholds.maxWindowSpreadHours {
            return .failure(.unstableWindow)
        }

        // Hysteresis — after a recent plan change, block another one unless the new
        // window is only a small (bounded) shift from the current one.
        if let last = state.planChangedAt, now.timeIntervalSince(last) < thresholds.cooldown {
            let currentStart = state.highRiskContexts.first { $0.placeLabel == context.placeLabel }?.startHour
            let shift = abs((currentStart ?? context.startHour) - context.startHour)
            if shift > thresholds.maxTimingShiftHours { return .failure(.onCooldown) }
        }

        return .success(())
    }
}

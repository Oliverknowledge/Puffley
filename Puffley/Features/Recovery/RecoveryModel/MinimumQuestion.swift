import Foundation

/// The Minimum Question Policy — Puffley has to *justify* every question it asks.
/// Most AI apps are built to keep talking; this one may interrupt for input ONLY
/// when the answer could genuinely change what it does next. When a moment matches
/// an established-but-ambiguous pattern, Puffley already knows the context, so it
/// asks for the ONE missing thing — "what's different today?" — as a single tap,
/// instead of re-asking what it already knows. Otherwise it stays silent.
public enum DifferenceFactor: String, Codable, CaseIterable, Sendable, Identifiable {
    case poorSleep, hardMeeting, withFriends, nothingObvious

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .poorSleep: "I slept badly"
        case .hardMeeting: "A difficult meeting"
        case .withFriends: "I'm with friends"
        case .nothingObvious: "Nothing obvious"
        }
    }
}

/// A single, justified question about *today* — framed against a pattern Puffley
/// has already learned, so it only asks for the delta.
public struct SurpriseQuestion: Equatable, Sendable {
    public let contextLabel: String
    public var prompt: String { "This looks like your \(contextLabel). What's different today?" }
    public let options: [DifferenceFactor]

    public init(contextLabel: String, options: [DifferenceFactor] = DifferenceFactor.allCases) {
        self.contextLabel = contextLabel
        self.options = options
    }
}

public enum MinimumQuestionPolicy {
    /// The interruption budget, as a rule. Ask ONLY when the answer could change the
    /// read — i.e. an established pattern exists (≥ `minEpisodes` resolved episodes in
    /// this context) AND its outcomes are genuinely MIXED (both a pass and a lapse),
    /// so today's delta could tip Puffley's interpretation — AND we haven't already
    /// captured today's factor. A settled pattern, a brand-new one, or an already-
    /// answered day all mean: stay silent. `nil` = don't ask.
    public static func question(contextLabel: String,
                                episodes: [EpisodeSummary],
                                alreadyAnsweredToday: Bool,
                                minEpisodes: Int = 3) -> SurpriseQuestion? {
        guard !alreadyAnsweredToday else { return nil }
        let resolved = episodes.filter { $0.outcome == "passed" || $0.outcome == "vaped" }
        guard resolved.count >= minEpisodes else { return nil }          // not established
        let passed = resolved.contains { $0.outcome == "passed" }
        let lapsed = resolved.contains { $0.outcome == "vaped" }
        guard passed && lapsed else { return nil }                       // settled → no new info needed
        return SurpriseQuestion(contextLabel: contextLabel)
    }
}

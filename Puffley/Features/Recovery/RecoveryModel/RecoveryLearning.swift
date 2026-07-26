import Foundation

/// The "Observe outcome → Learn → Update the next plan" step of the loop.
///
/// Given a completed `EpisodeSummary` and the current shared state, it produces
/// the transitions to apply AND the three user-facing lines (what happened / what
/// Puffley learned / what changes next). It is deterministic and the Recovery
/// Engine's authority: it decides when there IS enough to change something and,
/// crucially, when there is NOT (an explicit `noChangeInsufficientEvidence`) — so
/// the UI can honestly say "No change yet — we need more evidence." A Claude
/// endpoint may later propose the same transitions, but they still pass through
/// `RecoveryTransitionValidator` before reaching this reducer.
public enum RecoveryLearning {

    /// Below this many supported episodes in a context, the loop makes NO change.
    static let minEpisodesToAssert = 2

    public struct Result: Equatable {
        public let transitions: [RecoveryTransition]
        public let whatHappened: String
        public let whatLearned: String
        public let whatChangesNext: String
        /// Did the loop make a *substantive* change (beyond always recording the
        /// episode)? Recording the trace and an explicit no-op don't count.
        public var changed: Bool {
            transitions.contains { t in
                switch t {
                case .episodeRecorded, .noChangeInsufficientEvidence: false
                default: true
                }
            }
        }
    }

    public static func learn(from episode: EpisodeSummary,
                             state: PersonalRecoveryState,
                             now: Date = Date()) -> Result {
        let place = episode.placeLabel.isEmpty ? "there" : episode.placeLabel
        // This episode is always recorded — the trace exists even when nothing changes.
        let recorded: RecoveryTransition = .episodeRecorded(episode)

        // Count prior episodes for this place (including this one).
        let priorSamePlace = state.recentEpisodes.filter { $0.placeLabel == episode.placeLabel }.count + 1

        let happened = happenedLine(episode, place: place)

        // Not enough support yet → record the episode, change nothing else.
        guard priorSamePlace >= minEpisodesToAssert else {
            return Result(transitions: [recorded,
                                        .noChangeInsufficientEvidence(reason: "only \(priorSamePlace) episode(s) for \(place)")],
                          whatHappened: happened,
                          whatLearned: "Puffley noted this moment, but there isn't a clear pattern yet.",
                          whatChangesNext: "No change yet — we need more evidence.")
        }

        switch episode.outcome {
        case "passed", "stillCraving":
            // The context is confirmed high-risk AND the pause is holding up. Upsert
            // the hypothesis + the plan-affecting high-risk window, so Preparation
            // (which reads the shared model) can pre-arm earlier next time.
            var transitions: [RecoveryTransition] = [recorded]
            let statement = "Leaving \(place) has preceded a craving."
            if let existing = state.hypotheses.first(where: { $0.statement == statement && $0.status == .active }) {
                transitions.append(.hypothesisStrengthened(id: existing.id, evidenceIDs: [episode.id.uuidString]))
            } else {
                transitions.append(.hypothesisCreated(RecoveryHypothesis(
                    statement: statement, confidence: .medium, supportingEvidenceIDs: [episode.id.uuidString])))
            }
            let window = HighRiskContext(placeLabel: episode.placeLabel, startHour: max(0, episode.localHour - 1),
                                         endHour: min(23, episode.localHour + 1), confidence: .medium,
                                         supportingEvidenceIDs: [episode.id.uuidString])
            transitions.append(.triggerShiftDetected(window))
            transitions.append(.planUpdated(reason: "pre-arm the pause before leaving \(place)"))
            return Result(
                transitions: transitions,
                whatHappened: happened,
                whatLearned: "Leaving \(place) around \(hour(episode.localHour)) has now preceded \(priorSamePlace) cravings — and this time, you had your pause ready.",
                whatChangesNext: "Tomorrow, Puffley will pre-arm your pause before you leave \(place), around \(hour(episode.localHour)).")

        case "vaped":
            // A lapse in a prepared context is still evidence the window is hard,
            // but the intervention timing may need to change → one clarifying question.
            let q = LearningQuestion(question: "Would starting the pause a bit earlier help when you leave \(place)?",
                                     fromEpisodeID: episode.id)
            return Result(
                transitions: [recorded, .learningQuestionCreated(q)],
                whatHappened: happened,
                whatLearned: "Leaving \(place) is still a hard window. That's useful to know — not a failure.",
                whatChangesNext: "One question would help: would an earlier start make this window easier?")

        default:
            return Result(transitions: [recorded, .noChangeInsufficientEvidence(reason: "no recorded outcome")],
                          whatHappened: happened,
                          whatLearned: "This moment is recorded; there's no outcome to learn from yet.",
                          whatChangesNext: "No change yet — we need more evidence.")
        }
    }

    // MARK: copy
    private static func happenedLine(_ e: EpisodeSummary, place: String) -> String {
        let accepted = e.accepted == true ? "you started the prepared pause" : "Puffley offered a pause"
        let ending: String
        switch e.outcome {
        case "passed": ending = "and the craving passed"
        case "vaped": ending = "and you vaped this time"
        case "stillCraving": ending = "and you stayed with it"
        default: ending = ""
        }
        return "You left \(place), \(accepted), \(ending).".replacingOccurrences(of: ", .", with: ".")
    }
    private static func hour(_ h: Int) -> String {
        let hr = ((h + 11) % 12) + 1
        return "\(hr) \(h < 12 ? "am" : "pm")"
    }
}

import Foundation

/// The check that makes the product's central claim true: **every extracted item is
/// traceable to words somebody actually said.**
///
/// The server checks this first (`consultValidate.js`). This is the second gate, run
/// on the device against the transcript the device holds, and it exists because the
/// first gate is remote: a draft that arrived from a proxy that was modified, cached,
/// or simply out of date is still held to the rule here. Neither gate trusts the
/// other, and the rule is written once in each language against the same normaliser.
///
/// ## What happens to a failure
///
/// **The item is dropped; the draft survives.** This is the one place the feature
/// deliberately does *not* refuse the whole document, and the reasoning is specific:
/// unlike an imported plan — which is a finished instruction set where a partial
/// apply would produce something no clinician issued — a draft is *on its way to*
/// review. Dropping an ungrounded item and telling the clinician it was dropped
/// leaves them with a shorter, wholly-grounded draft they can still add to by hand.
/// Refusing the entire consultation because one quote drifted would throw away nine
/// good items to punish one bad one, and would push people towards not recording at
/// all.
///
/// What is *not* acceptable is silence. Every drop is reported in
/// `GroundingReport.dropped` and surfaced on the review screen, because an item
/// vanishing without explanation is exactly the opacity this feature exists to
/// remove.
public enum ConsultationGrounding {

    /// What survived, and what did not.
    public struct GroundingReport: Sendable, Equatable {
        public let draft: ConsultationDraft
        /// Items removed because their evidence did not hold up, each with the reason.
        public let dropped: [Dropped]

        public init(draft: ConsultationDraft, dropped: [Dropped] = []) {
            self.draft = draft
            self.dropped = dropped
        }

        public var isFullyGrounded: Bool { dropped.isEmpty }

        public struct Dropped: Sendable, Equatable, Identifiable {
            public let id: String
            /// What the AI proposed, so the clinician can add it back by hand if they
            /// recognise it as something they did say.
            public let text: String
            public let reason: Reason

            public init(id: String = UUID().uuidString, text: String, reason: Reason) {
                self.id = id
                self.text = text
                self.reason = reason
            }

            public enum Reason: String, Sendable, Equatable {
                /// No evidence at all was offered for it.
                case noEvidence
                /// A quote that is not in the transcript.
                case quoteNotFound
                /// A quote that is in the transcript, but not from the speaker it was
                /// attributed to. The most serious kind: it would put the clinician's
                /// authority behind the patient's words, or the reverse.
                case wrongSpeaker
                /// Too short to verify meaningfully.
                case quoteTooShort

                public var explanation: String {
                    switch self {
                    case .noEvidence:
                        return "Puffley couldn't point to anything in the recording for this."
                    case .quoteNotFound:
                        return "The words quoted for this aren't in the recording."
                    case .wrongSpeaker:
                        return "The words quoted for this were said by someone else."
                    case .quoteTooShort:
                        return "The quote for this was too short to check."
                    }
                }
            }
        }
    }

    /// Drop every item whose evidence does not hold, and report what went.
    public static func ground(_ draft: ConsultationDraft) -> GroundingReport {
        let transcript = draft.transcript
        var dropped: [GroundingReport.Dropped] = []

        /// A clinician-authored item carries no evidence and needs none — the
        /// clinician is the authority, so their own typing is grounded by definition.
        /// Everything else must earn its place.
        func holds(_ item: ConsultationDraft.DraftItem) -> Bool {
            if item.isClinicianAuthored { return true }
            guard let failure = firstFailure(for: item, in: transcript) else { return true }
            dropped.append(.init(text: item.text, reason: failure))
            return false
        }

        var grounded = draft

        // The goal is required, so a failing goal is emptied rather than deleted:
        // the review screen then shows an explicit "Puffley couldn't read a goal"
        // prompt the clinician can type into, which is far better than a draft that
        // silently has no goal at all.
        if !holds(draft.goal) {
            grounded.goal = ConsultationDraft.DraftItem(text: "", isClinicianAuthored: true, confidence: .low)
        }
        grounded.triggers = draft.triggers.filter(holds)
        grounded.interventions = draft.interventions.filter { holds($0.item) }
        grounded.prohibitions = draft.prohibitions.filter { holds($0.item) }
        grounded.escalations = draft.escalations.filter { holds($0.item) }

        // The taper gets the same check, and it must: it is the only extracted thing
        // that becomes a number the app computes with, so an ungrounded one is the most
        // consequential kind of invention this gate exists to catch.
        //
        // The asymmetry mirrors the goal's. A failing target or reaches-count is nil'd
        // and reported — the rest of the taper still stands. A failing `currentPerDay`
        // drops the WHOLE taper, because the others are meaningless without the number
        // the curve counts down from.
        if let taper = grounded.taper {
            if let failure = firstFailure(forCount: taper.currentPerDay, in: transcript) {
                dropped.append(.init(text: "Starting number: \(taper.currentPerDay.value) a day",
                                     reason: failure))
                grounded.taper = nil
            } else {
                var kept = taper
                if let target = taper.targetPerDay,
                   let failure = firstFailure(forCount: target, in: transcript) {
                    dropped.append(.init(text: "Target: \(target.value) a day", reason: failure))
                    kept = ContinuityPlan.Taper(currentPerDay: kept.currentPerDay,
                                                targetPerDay: nil,
                                                weeklyReductionPercent: kept.weeklyReductionPercent,
                                                reachesPerDay: kept.reachesPerDay)
                }
                if let reaches = kept.reachesPerDay,
                   let failure = firstFailure(forCount: reaches, in: transcript) {
                    dropped.append(.init(text: "Reaches for it \(reaches.value) times a day",
                                         reason: failure))
                    kept = ContinuityPlan.Taper(currentPerDay: kept.currentPerDay,
                                                targetPerDay: kept.targetPerDay,
                                                weeklyReductionPercent: kept.weeklyReductionPercent,
                                                reachesPerDay: nil)
                }
                grounded.taper = kept
            }
        }

        return GroundingReport(draft: grounded, dropped: dropped)
    }

    /// Why a sourced number's quote fails, or `nil` if it holds.
    ///
    /// A number carries one quote rather than a list of citations, so this is the same
    /// rule as `firstFailure(for:in:)` minus the per-citation loop: long enough to
    /// verify, and genuinely present in what someone said. Speaker attribution is not
    /// re-checked here — the server already bound the quote to a turn and a speaker,
    /// and a count carries no speaker of its own to disagree with.
    static func firstFailure(forCount count: ContinuityPlan.SourcedCount,
                             in transcript: ConsultationTranscript) -> GroundingReport.Dropped.Reason? {
        let quote = count.source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !quote.isEmpty else { return .noEvidence }
        guard ConsultationTranscript.normalised(quote).count >= ConsultationTranscript.minimumQuoteCharacters else {
            return .quoteTooShort
        }
        let normalised = ConsultationTranscript.normalised(quote)
        let found = transcript.turns.contains {
            ConsultationTranscript.normalised($0.text).contains(normalised)
        }
        return found ? nil : .quoteNotFound
    }

    /// Why this item's evidence fails, or `nil` if it holds.
    ///
    /// **Every citation must hold, not merely one.** An item citing one real quote
    /// and one invented one is not two-thirds true — it is an item making a claim the
    /// transcript does not support, and the invented half is precisely what a reader
    /// would find most persuasive.
    static func firstFailure(for item: ConsultationDraft.DraftItem,
                             in transcript: ConsultationTranscript) -> GroundingReport.Dropped.Reason? {
        guard !item.evidence.isEmpty else { return .noEvidence }

        for citation in item.evidence {
            let quote = citation.quote.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ConsultationTranscript.normalised(quote).count >= ConsultationTranscript.minimumQuoteCharacters else {
                return .quoteTooShort
            }
            // Preferred: the exact turn it claims to come from. A citation that names
            // a turn and is right about it is the strongest form, and it is what the
            // extractor is asked for.
            if transcript.contains(quote: quote, inTurn: citation.turnID) {
                guard transcript.turn(id: citation.turnID)?.speaker == citation.speaker else {
                    return .wrongSpeaker
                }
                continue
            }
            // Fallback: the words are somewhere in what that speaker said. Accepted
            // because turn boundaries are an artefact of how words were folded, not
            // of what was said — a sentence spanning a re-fold is still that person's
            // sentence. The speaker attribution is *not* relaxed with it.
            if transcript.contains(quote: quote, spokenBy: citation.speaker) { continue }
            // Present, but from the other person. Reported distinctly because it is a
            // different and worse failure than a quote that simply is not there.
            if transcript.contains(quote: quote, spokenBy: other(citation.speaker)) { return .wrongSpeaker }
            return .quoteNotFound
        }
        return nil
    }

    /// The speaker a misattributed quote most likely belongs to. `unknown` maps to
    /// itself: there is no "other" to swap it with, so a quote attributed to nobody
    /// that is not found simply reads as not found.
    private static func other(_ speaker: ConsultationTranscript.Speaker) -> ConsultationTranscript.Speaker {
        switch speaker {
        case .clinician: return .patient
        case .patient:   return .clinician
        case .unknown:   return .unknown
        }
    }
}

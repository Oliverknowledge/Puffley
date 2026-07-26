import Foundation

/// What was actually said in the room, as speaker-attributed turns on a timeline.
///
/// This is the **only** source of authority in the whole clinician feature. Every
/// item in a draft plan points back into this transcript by turn and by quote, and
/// an item whose quote is not genuinely present here is refused rather than shown.
/// The product's entire claim — *the AI extracts, it never invents* — is only as
/// true as that check, so the check lives on the model itself rather than in a view.
///
/// **Turns, not a wall of text.** Diarisation gives each word a speaker and a
/// timestamp; folding words into turns is what lets an evidence citation say
/// "Patient, 04:18" and mean it. A flat string could not distinguish the clinician
/// proposing something from the patient agreeing to it, and that distinction is the
/// difference between a plan and a suggestion.
public struct ConsultationTranscript: Codable, Sendable, Equatable {

    public let turns: [Turn]
    /// Wall-clock length of the recording. Kept because a citation timestamp is only
    /// meaningful against a known duration — and because a citation claiming a time
    /// past the end of the recording is a citation into nothing.
    public let durationSeconds: TimeInterval

    public init(turns: [Turn], durationSeconds: TimeInterval) {
        self.turns = turns
        self.durationSeconds = durationSeconds
    }

    /// One continuous stretch of one person speaking.
    public struct Turn: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let speaker: Speaker
        public let text: String
        public let startSeconds: TimeInterval
        public let endSeconds: TimeInterval

        public init(id: String, speaker: Speaker, text: String,
                    startSeconds: TimeInterval, endSeconds: TimeInterval) {
            self.id = id
            self.speaker = speaker
            self.text = text
            self.startSeconds = startSeconds
            self.endSeconds = endSeconds
        }

        /// `04:18` — the form a citation is displayed at, and the form a clinician
        /// can scrub to.
        public var timecode: String { ConsultationTranscript.timecode(startSeconds) }
    }

    /// Who was speaking.
    ///
    /// **`unknown` is a real answer, not a failure.** Diarisation occasionally cannot
    /// separate two voices — a third person in the room, someone talking over another.
    /// Guessing would attribute words to a clinician who did not say them, which is
    /// the exact failure this feature exists to prevent, so the uncertainty is
    /// preserved and carried all the way to the review screen.
    public enum Speaker: String, Codable, Sendable, Equatable, CaseIterable {
        case clinician
        case patient
        case unknown

        /// How the person is named on screen and in a citation.
        public var label: String {
            switch self {
            case .clinician: return "Clinician"
            case .patient:   return "Patient"
            case .unknown:   return "Unattributed"
            }
        }

        /// The other identified voice. `unknown` maps to itself: it is not one of the
        /// two being exchanged, and giving it a name here would invent exactly the
        /// attribution a swap exists to correct.
        public var swapped: Speaker {
            switch self {
            case .clinician: return .patient
            case .patient:   return .clinician
            case .unknown:   return .unknown
            }
        }
    }

    // MARK: - Attribution

    /// Whether this recording established who was speaking.
    ///
    /// Derived from the turns rather than stored, so it cannot disagree with them.
    /// This is the single fact that decides whether evidence can carry a name — and
    /// therefore whether the clinician must confirm attribution by hand before a plan
    /// can be issued.
    public enum Attribution: Sendable, Equatable {
        /// Two voices were separated. Evidence names a clinician and a patient.
        case identified
        /// One voice, or voices that could not be told apart. Every turn is
        /// `unknown`, and no item's evidence may claim a speaker.
        case unattributed
        /// Some turns were separated and some were not — a third person in the room,
        /// or a stretch of people talking over each other.
        case partial
    }

    public var attribution: Attribution {
        var named = false
        var anonymous = false
        for turn in turns where !turn.text.trimmed.isEmpty {
            if turn.speaker == .unknown { anonymous = true } else { named = true }
        }
        switch (named, anonymous) {
        case (true, false):  return .identified
        case (false, true):  return .unattributed
        case (true, true):   return .partial
        // There is no speech here at all — a hand-written plan, or a recording that
        // captured nothing. Nothing was misattributed because nothing was attributed:
        // whatever the draft says came from the clinician typing it, and they are the
        // authority. Treated as `identified` so a plan with no AI in it is never asked
        // to vouch for an extraction that never happened.
        case (false, false): return .identified
        }
    }

    /// Whether this recording actually separated **two** named voices.
    ///
    /// Distinct from `attribution == .identified`, and the difference matters at two
    /// edges. A transcript with no speech at all is `.identified` — nothing was
    /// misattributed, so there is nothing for a clinician to vouch for — but it has no
    /// voices to exchange. A one-sided recording where diarisation named every turn
    /// `clinician` is likewise `.identified`, and swapping it would silently reassign
    /// the whole consultation to a patient who was never heard.
    ///
    /// So: `attribution` answers "is anything unverified?"; this answers "are there two
    /// voices to swap?". Both are needed and neither substitutes for the other.
    public var hasTwoIdentifiedSpeakers: Bool {
        var seen: Set<Speaker> = []
        for turn in turns where !turn.text.trimmed.isEmpty { seen.insert(turn.speaker) }
        return seen == [.clinician, .patient]
    }

    /// The same recording with the two identified voices exchanged.
    ///
    /// **Diarisation guesses which voice is the clinician** — `mapSpeakers` takes
    /// whoever spoke first, which is right most of the time and wrong often enough to
    /// need an undo. This is that undo, and it is deliberately the *only* one: a
    /// clinician may say "you have us the wrong way round", never "this particular
    /// sentence was actually mine". Per-quote editing would let someone hand-assemble
    /// an attribution the recording does not support, which is precisely the forgery
    /// this feature exists to make impossible.
    ///
    /// `unknown` is left alone. It is not one of the two voices being exchanged, and
    /// promoting it here would invent the attribution the swap exists to correct.
    /// Everything else — ids, text, timings, order — is carried through untouched.
    public func swappingSpeakers() -> ConsultationTranscript {
        ConsultationTranscript(
            turns: turns.map {
                Turn(id: $0.id, speaker: $0.speaker.swapped, text: $0.text,
                     startSeconds: $0.startSeconds, endSeconds: $0.endSeconds)
            },
            durationSeconds: durationSeconds)
    }

    /// Whether the clinician has to confirm attribution by hand before approving.
    ///
    /// True whenever the recording produced speech that could not be attributed — a
    /// partial split included, because the unnamed stretch is exactly where a wrong
    /// assumption would hide. False for a clean two-voice recording, and false for a
    /// hand-written plan, which carries no extracted evidence to verify.
    public var requiresAttributionVerification: Bool { attribution != .identified }

    // MARK: - Reading

    public var isEmpty: Bool { turns.allSatisfy { $0.text.trimmed.isEmpty } }

    public func turn(id: String) -> Turn? { turns.first { $0.id == id } }

    /// Everything one person said, in order. Used to check a quote attributed to a
    /// speaker without letting it match the other speaker's words.
    public func turns(by speaker: Speaker) -> [Turn] { turns.filter { $0.speaker == speaker } }

    /// The turns immediately around a citation, so the review screen can show an
    /// exchange rather than an isolated fragment. A quote is far more checkable when
    /// the clinician can see what prompted it.
    public func context(around turnID: String, radius: Int = 1) -> [Turn] {
        guard let index = turns.firstIndex(where: { $0.id == turnID }) else { return [] }
        let lower = max(turns.startIndex, index - radius)
        let upper = min(turns.index(before: turns.endIndex), index + radius)
        return Array(turns[lower...upper])
    }

    /// The whole consultation as attributed text. This is what is sent for
    /// extraction — with the speaker labels intact, because an extractor that cannot
    /// tell who said what cannot honestly attribute anything.
    public var attributedText: String {
        turns.map { "[\($0.timecode)] \($0.speaker.label): \($0.text)" }.joined(separator: "\n")
    }

    // MARK: - Grounding

    /// Whether `quote` genuinely appears in the given turn.
    ///
    /// **Normalised, then contiguous.** Case, curly versus straight apostrophes, and
    /// punctuation are normalised away, because speech-to-text renders those
    /// inconsistently and rejecting a real quote over a comma would make the check
    /// useless in practice. What is *not* forgiven is word order or omission: the
    /// words must appear together, in sequence. That is what stops two real fragments
    /// from being stitched into a sentence nobody said.
    ///
    /// This is deliberately the same rule the server applies. The server is the first
    /// gate and this is the second — a draft that reached the device by any other
    /// route is still held to it.
    public func contains(quote: String, inTurn turnID: String) -> Bool {
        guard let turn = turn(id: turnID) else { return false }
        return Self.normalised(turn.text).contains(Self.normalised(quote))
    }

    /// Whether `quote` appears anywhere this speaker spoke. Used when a citation
    /// names a speaker but the turn it came from has been re-folded — the attribution
    /// still has to hold.
    public func contains(quote: String, spokenBy speaker: Speaker) -> Bool {
        let needle = Self.normalised(quote)
        return turns(by: speaker).contains { Self.normalised($0.text).contains(needle) }
    }

    /// The shortest quote worth verifying. Below this a "quote" matches almost any
    /// transcript by accident, so a citation this short is treated as no citation at
    /// all rather than as a passing one.
    public static let minimumQuoteCharacters = 8

    /// Lowercased, apostrophes unified, punctuation folded to spaces, whitespace
    /// collapsed. Mirrors the server's `norm()` exactly; the two must not drift, or a
    /// quote could pass one gate and fail the other.
    public static func normalised(_ text: String) -> String {
        var result = text.lowercased()
        for curly in ["\u{2019}", "\u{2018}", "\u{02BC}"] {
            result = result.replacingOccurrences(of: curly, with: "'")
        }
        let folded = result.map { character -> Character in
            if character.isLetter || character.isNumber || character == "'" { return character }
            return " "
        }
        return String(folded).split(separator: " ").joined(separator: " ")
    }

    /// `04:18`. Minutes and seconds only — a consultation that ran past an hour is
    /// not a thing this feature needs to render, and `1:04:18` in a chip is noise.
    public static func timecode(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}


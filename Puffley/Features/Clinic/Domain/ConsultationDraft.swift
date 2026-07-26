import Foundation

/// The draft Continuity Plan, before anyone has approved it.
///
/// **A draft is not a plan.** It is what the AI *read* in the consultation, laid out
/// so a clinician can check it against what they remember saying. It carries things a
/// plan deliberately does not — full evidence with speaker and timestamp, per-item
/// confidence, an edited/removed flag, and the AI's own uncertainty — because all of
/// those exist to be *reviewed*, and once the review is done they have served their
/// purpose. `ContinuityPlanRendering` turns an approved draft into the v1 plan the
/// patient app already knows how to receive.
///
/// **Nothing here has authority.** Every field is a proposal. The type is a value
/// type with `with…` mutators rather than a mutable object precisely so that "the
/// clinician changed this" is an explicit, traceable act rather than a field someone
/// wrote to.
public struct ConsultationDraft: Sendable, Equatable {

    public var patientFirstName: String
    public var clinicianDisplayName: String
    /// The single goal, in plain English. Required — a plan with no goal is a plan
    /// with nothing to continue.
    public var goal: DraftItem
    public var triggers: [DraftItem]
    public var interventions: [InterventionItem]
    public var prohibitions: [ProhibitionItem]
    public var escalations: [EscalationItem]
    public var reviewDate: Date?
    /// Second-person summary shown to the patient. Written by the AI, edited by the
    /// clinician, and screened before it can be shown.
    public var patientSummary: String?
    /// What the extraction was unsure about, in its own words. Reported to the
    /// clinician, never resolved by guessing.
    public var uncertainties: [String]
    public var overallConfidence: Confidence

    /// The taper the consultation established, when the numbers were spoken.
    ///
    /// Deliberately **not** part of `allItems`: it is one object with three fields, not
    /// more statements. Adding it there would corrupt `includedItemCount`, which the
    /// review screen reports as a count of things the clinician said.
    public var taper: ContinuityPlan.Taper?

    /// The clinician's explicit confirmation that the evidence is theirs and the
    /// patient's, taken when the recording could not establish who was speaking.
    ///
    /// **This is a signature, not a checkbox.** When attribution is unknown, the
    /// quotes on this draft are real words with no name attached, and the only person
    /// who can supply the name is the clinician who was in the room. Until they say so,
    /// the draft is not approvable — so the guarantee "Puffley never invents a speaker"
    /// is kept by *requiring a human* rather than by degrading quietly.
    ///
    /// Meaningless when attribution is `.identified`, and never asked for there.
    public var attributionConfirmed: Bool = false

    /// The transcript everything above points into. Held on the draft so evidence can
    /// be resolved to real turns without threading it separately through every view.
    ///
    /// **Settable for exactly one reason: `swappingSpeakers()`.** Nothing else may
    /// replace it. The words, ids and timings are a record of the recording and are
    /// never editable; the speaker split is the one part of it that was a *guess*, and
    /// correcting that guess has to move the transcript and every citation together to
    /// keep the draft grounded. `private(set)` would forbid the whole-value `swapped.
    /// transcript = …` this type's own `with…` idiom depends on.
    public internal(set) var transcript: ConsultationTranscript

    public init(patientFirstName: String,
                clinicianDisplayName: String,
                goal: DraftItem,
                triggers: [DraftItem] = [],
                interventions: [InterventionItem] = [],
                prohibitions: [ProhibitionItem] = [],
                escalations: [EscalationItem] = [],
                reviewDate: Date? = nil,
                patientSummary: String? = nil,
                uncertainties: [String] = [],
                overallConfidence: Confidence = .medium,
                taper: ContinuityPlan.Taper? = nil,
                transcript: ConsultationTranscript) {
        self.patientFirstName = patientFirstName
        self.clinicianDisplayName = clinicianDisplayName
        self.goal = goal
        self.triggers = triggers
        self.interventions = interventions
        self.prohibitions = prohibitions
        self.escalations = escalations
        self.reviewDate = reviewDate
        self.patientSummary = patientSummary
        self.uncertainties = uncertainties
        self.overallConfidence = overallConfidence
        self.taper = taper
        self.transcript = transcript
    }

    public enum Confidence: String, Sendable, Equatable, CaseIterable {
        case low, medium, high
    }

    // MARK: - Items

    /// One extracted statement, its evidence, and what the clinician has done to it.
    public struct DraftItem: Sendable, Equatable, Identifiable {
        public let id: String
        /// What the plan will say. Editable — this is the field a clinician rewrites.
        public var text: String
        /// What the AI originally read, kept even after an edit so the review screen
        /// can show that a human changed it and to what.
        public let extractedText: String
        /// Where it came from. **Never edited** — evidence is a fact about the
        /// recording, so a clinician rewriting an item does not get to rewrite what
        /// was said. An edited item shows as clinician-authored instead.
        public let evidence: [EvidenceCitation]
        /// Excluded from the plan without being forgotten. A removed item stays
        /// visible and restorable during review, because "the AI proposed this and I
        /// declined it" is information the clinician may want back.
        public var isRemoved: Bool
        /// Added by the clinician rather than extracted. Carries no evidence, and is
        /// labelled as theirs rather than borrowing the AI's provenance.
        public let isClinicianAuthored: Bool
        public let confidence: Confidence

        public init(id: String = UUID().uuidString,
                    text: String,
                    extractedText: String? = nil,
                    evidence: [EvidenceCitation] = [],
                    isRemoved: Bool = false,
                    isClinicianAuthored: Bool = false,
                    confidence: Confidence = .medium) {
            self.id = id
            self.text = text
            self.extractedText = extractedText ?? text
            self.evidence = evidence
            self.isRemoved = isRemoved
            self.isClinicianAuthored = isClinicianAuthored
            self.confidence = confidence
        }

        /// The same item with each citation's speaker exchanged.
        ///
        /// Identity is preserved (`id`), so a swap does not look to SwiftUI like every
        /// row being replaced, and neither the wording nor the edited/removed state is
        /// touched — a clinician correcting who spoke is not withdrawing their edits.
        func swappingSpeakers() -> DraftItem {
            DraftItem(id: id, text: text, extractedText: extractedText,
                      evidence: evidence.map { $0.swappingSpeakers() },
                      isRemoved: isRemoved, isClinicianAuthored: isClinicianAuthored,
                      confidence: confidence)
        }

        /// True once the clinician has changed the wording. Compared on trimmed text
        /// so trailing whitespace is not an "edit".
        public var isEdited: Bool {
            text.trimmingCharacters(in: .whitespacesAndNewlines)
                != extractedText.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        /// Whether this item counts towards the plan.
        public var isIncluded: Bool {
            !isRemoved && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        /// How this item should present itself. Drives the shared `ProvenanceLevel`
        /// system, so a clinician's own words never render at AI weight and an AI
        /// reading never renders as a recorded fact.
        public var authorship: Authorship {
            if isClinicianAuthored { return .clinicianAuthored }
            if isEdited { return .clinicianEdited }
            return .extracted
        }

        public func edited(to newText: String) -> DraftItem {
            var copy = self
            copy.text = newText
            return copy
        }

        public func removed(_ removed: Bool = true) -> DraftItem {
            var copy = self
            copy.isRemoved = removed
            return copy
        }
    }

    /// Who is responsible for an item's wording, which decides how it is displayed
    /// and what may be claimed about it.
    public enum Authorship: Sendable, Equatable {
        /// The AI read it and nobody has changed it. Shows its evidence.
        case extracted
        /// The AI read it and the clinician rewrote it. Shows the evidence *and* the
        /// original, because the change is the interesting part.
        case clinicianEdited
        /// The clinician typed it. No evidence, and none implied.
        case clinicianAuthored
    }

    /// A move Puffley may offer, plus the modality it maps to.
    public struct InterventionItem: Sendable, Equatable, Identifiable {
        public var item: DraftItem
        /// The schema modality. Optional because the clinician's words may not map to
        /// anything Puffley implements, and inventing a mapping would authorise a move
        /// they never named.
        public var kind: ContinuityPlan.Intervention.Kind?

        public var id: String { item.id }

        public init(item: DraftItem, kind: ContinuityPlan.Intervention.Kind? = nil) {
            self.item = item
            self.kind = kind
        }
    }

    /// A topic Puffley must refuse.
    public struct ProhibitionItem: Sendable, Equatable, Identifiable {
        public var topic: ContinuityPlan.ProhibitedTopic
        public var item: DraftItem

        public var id: String { item.id }

        public init(topic: ContinuityPlan.ProhibitedTopic, item: DraftItem) {
            self.topic = topic
            self.item = item
        }

        /// `medication` holds with or without a plan, so a clinician cannot remove it
        /// and the review screen does not offer to. Stated here so the rule has one
        /// home rather than being re-derived in the UI.
        public var isAlwaysEnforced: Bool {
            ContinuityAuthority.alwaysProhibited.contains(topic)
        }
    }

    /// When the patient should go back to a person.
    public struct EscalationItem: Sendable, Equatable, Identifiable {
        public var action: ContinuityPlan.EscalationRule.Action
        public var item: DraftItem

        public var id: String { item.id }

        public init(action: ContinuityPlan.EscalationRule.Action, item: DraftItem) {
            self.action = action
            self.item = item
        }
    }

    // MARK: - Reading

    /// Every item on the draft, in review order. One list so the UI, the counters and
    /// the tests all agree on what "the items" means.
    public var allItems: [DraftItem] {
        [goal] + triggers + interventions.map(\.item) + prohibitions.map(\.item) + escalations.map(\.item)
    }

    public var includedItemCount: Int { allItems.filter(\.isIncluded).count }

    public var editedItemCount: Int { allItems.filter { $0.isIncluded && $0.isEdited }.count }

    /// Items the clinician has excluded. Surfaced so the approval screen can say what
    /// is *not* in the plan — an omission is as much a clinical decision as an
    /// inclusion.
    public var removedItems: [DraftItem] { allItems.filter(\.isRemoved) }

    /// Whether the clinician still owes an explicit confirmation of who said what.
    /// True only when the recording could not establish it and they have not yet
    /// confirmed — so a normal two-voice consultation never sees this.
    public var needsAttributionConfirmation: Bool {
        transcript.requiresAttributionVerification && !attributionConfirmed
    }

    /// Whether this draft is complete enough to approve. A missing review date is
    /// deliberately **not** blocking: the plan type imposes its own expiry, so a plan
    /// without one is safe, merely shorter-lived than the clinician may expect.
    ///
    /// Unconfirmed attribution **is** blocking. A plan is an instrument of the
    /// clinician's authority, and when the recording could not say whose words the
    /// evidence is, that authority has not been established by anything except an
    /// assumption. Requiring one deliberate tap is what keeps "never silently
    /// attribute authority" true in the case where it is easiest to break.
    public var isApprovable: Bool { goal.isIncluded && !needsAttributionConfirmation }

    /// Every citation on the draft, for the "check the evidence" pass.
    public var allEvidence: [EvidenceCitation] { allItems.flatMap(\.evidence) }

    // MARK: - Correcting the speaker split

    /// Whether exchanging the two voices is a coherent thing to offer.
    ///
    /// Requires two *actually identified* voices — not merely "nothing unverified".
    /// Those come apart at the edges and must not be conflated: an unattributed
    /// transcript has no split to invert, and a hand-written plan has no recording at
    /// all, yet both are `.identified` for the purposes of the approval gate (nothing
    /// there was misattributed). Asking `hasTwoIdentifiedSpeakers` answers the question
    /// this control actually poses.
    public var canSwapSpeakers: Bool { transcript.hasTwoIdentifiedSpeakers }

    /// The same draft with the clinician and the patient exchanged, everywhere.
    ///
    /// **Transcript and evidence move together or not at all.** `ConsultationGrounding`
    /// checks each citation's speaker against its turn's speaker, so swapping one side
    /// alone would turn every previously-valid citation into a `wrongSpeaker` failure
    /// and empty the draft. Doing both in one pure transformation is what keeps the
    /// draft grounded across the correction — and is why this lives here rather than in
    /// a view holding a `@State var speakersSwapped`.
    ///
    /// Quotes, timestamps, turn ids, ordering, edits, removals and clinician-authored
    /// items are all carried through untouched. The *only* thing that changes is which
    /// name sits on each piece of evidence.
    public func swappingSpeakers() -> ConsultationDraft {
        var swapped = self
        swapped.transcript = transcript.swappingSpeakers()
        swapped.goal = goal.swappingSpeakers()
        swapped.triggers = triggers.map { $0.swappingSpeakers() }
        swapped.interventions = interventions.map {
            InterventionItem(item: $0.item.swappingSpeakers(), kind: $0.kind)
        }
        swapped.prohibitions = prohibitions.map {
            ProhibitionItem(topic: $0.topic, item: $0.item.swappingSpeakers())
        }
        swapped.escalations = escalations.map {
            EscalationItem(action: $0.action, item: $0.item.swappingSpeakers())
        }
        return swapped
    }
}

/// One piece of evidence: who said it, what they said, and when.
///
/// **The quote is verbatim and the timestamp is real.** Both are checked against the
/// transcript before a draft is ever shown (`ConsultationGrounding`), and a citation
/// that fails is not repaired — the item carrying it is refused. A citation is the
/// product's promise made concrete, so it is the one thing that cannot be
/// approximate.
public struct EvidenceCitation: Sendable, Equatable, Identifiable, Codable {
    public let id: String
    /// The turn this quote was taken from.
    public let turnID: String
    public let speaker: ConsultationTranscript.Speaker
    /// The clinician's or patient's own words, character for character.
    public let quote: String
    /// Where in the recording, for display and for scrubbing back to.
    public let atSeconds: TimeInterval

    public init(id: String = UUID().uuidString,
                turnID: String,
                speaker: ConsultationTranscript.Speaker,
                quote: String,
                atSeconds: TimeInterval) {
        self.id = id
        self.turnID = turnID
        self.speaker = speaker
        self.quote = quote
        self.atSeconds = atSeconds
    }

    /// The same citation attributed to the other voice.
    ///
    /// **Only the name changes.** The quote, the turn it came from and the time it was
    /// said are facts about the recording, and a correction to who was speaking does
    /// not make any of them less true. `id` is preserved so the citation stays the same
    /// citation rather than becoming a new one.
    func swappingSpeakers() -> EvidenceCitation {
        EvidenceCitation(id: id, turnID: turnID, speaker: speaker.swapped,
                         quote: quote, atSeconds: atSeconds)
    }

    public var timecode: String { ConsultationTranscript.timecode(atSeconds) }

    /// `Patient, 04:18` — the attribution line under a quote.
    public var attribution: String { "\(speaker.label), \(timecode)" }
}

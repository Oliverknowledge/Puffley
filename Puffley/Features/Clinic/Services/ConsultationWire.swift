import Foundation

/// The wire shapes between the app and the proxy, and the one place a server response
/// becomes a `ConsultationDraft`.
///
/// **The device re-grounds everything the server already grounded.** `draft(…)` runs
/// `ConsultationGrounding` against the transcript held *here* before returning. That
/// is not belt-and-braces theatre: the server validated against the transcript it was
/// sent, and this checks against the transcript the clinician is looking at. If a
/// proxy is stale, modified, or simply not the one that produced this transcript, the
/// check still holds — and the rule is written once on each side against the same
/// normaliser rather than trusted across the wire.

// MARK: - Outbound

struct ExtractPacket: Encodable {
    let today: String
    let patientFirstName: String
    let transcript: TranscriptPayload
    let answers: [ClarificationAnswer]

    struct TranscriptPayload: Encodable {
        let turns: [Turn]
        let durationSeconds: TimeInterval

        init(_ transcript: ConsultationTranscript) {
            turns = transcript.turns.map {
                Turn(id: $0.id, speaker: $0.speaker.rawValue, text: $0.text,
                     startSeconds: $0.startSeconds, endSeconds: $0.endSeconds)
            }
            durationSeconds = transcript.durationSeconds
        }

        struct Turn: Encodable {
            let id: String
            let speaker: String
            let text: String
            let startSeconds: TimeInterval
            let endSeconds: TimeInterval
        }
    }
}

// MARK: - Inbound

struct ErrorWire: Decodable { let error: String }

struct TranscriptWire: Decodable {
    let turns: [Turn]
    let durationSeconds: TimeInterval
    let speakerConfidence: String

    struct Turn: Decodable {
        let id: String
        let speaker: String
        let text: String
        let startSeconds: TimeInterval
        let endSeconds: TimeInterval
    }
}

struct ExtractWire: Decodable {
    let status: String
    let questions: [Question]?

    let goal: Item?
    let triggers: [Item]?
    let interventions: [Intervention]?
    let prohibitions: [Prohibition]?
    let escalations: [Escalation]?
    let reviewDate: String?
    let patientSummary: String?
    let uncertainties: [String]?
    let confidence: String?
    let taper: Taper?

    /// The taper as the server sends it: counts with evidence, and no rate — that is a
    /// clinical decision the app asks the clinician for rather than extracting.
    struct Taper: Decodable {
        let currentPerDay: Count?
        let targetPerDay: Count?
        let reachesPerDay: Count?

        struct Count: Decodable {
            let value: Int
            let evidence: [Evidence]
        }
    }

    struct Question: Decodable {
        let id: String
        let question: String
        let why: String
        let options: [String]
    }

    struct Evidence: Decodable {
        let turnId: String
        let speaker: String
        let quote: String
    }

    struct Item: Decodable {
        let text: String
        let evidence: [Evidence]
    }

    struct Intervention: Decodable {
        let text: String
        let kind: String
        let evidence: [Evidence]
    }

    struct Prohibition: Decodable {
        let topic: String
        let evidence: [Evidence]
    }

    struct Escalation: Decodable {
        let condition: String
        let action: String
        let evidence: [Evidence]
    }

    /// Build the draft, then ground it against the transcript this device holds.
    ///
    /// An item whose evidence does not survive is dropped and reported — see
    /// `ConsultationGrounding` for why a draft drops items where an imported *plan*
    /// would be refused whole.
    func draft(transcript: ConsultationTranscript, patientFirstName: String) throws -> ConsultationDraft {
        guard let goal else { throw ConsultationClientError.decoding }

        let assembled = ConsultationDraft(
            patientFirstName: patientFirstName,
            // Filled in by the clinician on the review screen. Deliberately not
            // extracted: a name read out of a transcript is a name the AI guessed, and
            // it is the one field that makes clinician authorship true.
            clinicianDisplayName: "",
            goal: item(goal, in: transcript),
            triggers: (triggers ?? []).map { item($0, in: transcript) },
            interventions: (interventions ?? []).map {
                ConsultationDraft.InterventionItem(
                    item: item(.init(text: $0.text, evidence: $0.evidence), in: transcript),
                    kind: ContinuityPlan.Intervention.Kind(rawValue: $0.kind)
                )
            },
            prohibitions: (prohibitions ?? []).compactMap { wire in
                // An unrecognised topic is dropped rather than mapped to a neighbour:
                // guessing which prohibition a clinician meant is exactly the kind of
                // helpfulness that produces a plan nobody agreed to.
                guard let topic = ContinuityPlan.ProhibitedTopic(rawValue: wire.topic) else { return nil }
                return ConsultationDraft.ProhibitionItem(
                    topic: topic,
                    item: item(.init(text: Self.label(for: topic), evidence: wire.evidence), in: transcript)
                )
            },
            escalations: (escalations ?? []).compactMap { wire in
                guard let action = ContinuityPlan.EscalationRule.Action(rawValue: wire.action) else { return nil }
                return ConsultationDraft.EscalationItem(
                    action: action,
                    item: item(.init(text: wire.condition, evidence: wire.evidence), in: transcript)
                )
            },
            reviewDate: reviewDate.flatMap(ContinuityPlanDates.day),
            patientSummary: patientSummary,
            uncertainties: uncertainties ?? [],
            overallConfidence: ConsultationDraft.Confidence(rawValue: confidence ?? "medium") ?? .medium,
            taper: taperValue,
            transcript: transcript
        )
        return assembled
    }

    /// The taper, or `nil`.
    ///
    /// **The anchor is required.** `currentPerDay` is what the whole curve counts down
    /// from, so a taper missing it is not a partial taper — it is dropped entirely
    /// rather than handed on as something the app would have to guess the start of.
    /// The server refuses this shape too; this is the second gate, on the device.
    ///
    /// The rate is absent by construction: the wire has no field for it, because it is
    /// answered by the clinician (`ClinicSessionState.askForPaceIfMissing`) rather than
    /// extracted from speech.
    private var taperValue: ContinuityPlan.Taper? {
        guard let taper, let current = taper.currentPerDay else { return nil }
        return ContinuityPlan.Taper(
            currentPerDay: count(current),
            targetPerDay: taper.targetPerDay.map(count),
            weeklyReductionPercent: nil,
            reachesPerDay: taper.reachesPerDay.map(count))
    }

    /// A number keeps the first quote that produced it, exactly as the text items do.
    /// An empty quote is left empty rather than invented — `ContinuityPlanDecoder`
    /// refuses it at render, which is while the clinician is still in the room.
    private func count(_ wire: Taper.Count) -> ContinuityPlan.SourcedCount {
        ContinuityPlan.SourcedCount(value: wire.value, source: wire.evidence.first?.quote ?? "")
    }

    private func item(_ wire: Item, in transcript: ConsultationTranscript) -> ConsultationDraft.DraftItem {
        ConsultationDraft.DraftItem(
            text: wire.text,
            evidence: wire.evidence.map {
                EvidenceCitation(turnID: $0.turnId,
                                 speaker: ConsultationTranscript.Speaker(rawValue: $0.speaker) ?? .unknown,
                                 quote: $0.quote,
                                 // The timestamp is taken from the TURN, never from the
                                 // model. A time the model reported would be a number it
                                 // wrote; a time read off the turn is a fact about the
                                 // recording, and "Patient, 04:18" has to be the latter.
                                 atSeconds: transcript.turn(id: $0.turnId)?.startSeconds ?? 0)
            }
        )
    }

    /// Patient-facing wording for a prohibited topic. Composed here from a closed enum
    /// rather than taken from the model, so what a patient reads about a boundary is
    /// always the app's own words. Matches `ContinuityPlanSummaryView`.
    static func label(for topic: ContinuityPlan.ProhibitedTopic) -> String {
        switch topic {
        case .medication:    return "Medicines, patches and strengths"
        case .dosage:        return "How much of something to take"
        case .diagnosis:     return "Whether you have a condition"
        case .referral:      return "Referrals and waiting lists"
        case .otherClinical: return "Other clinical questions"
        }
    }
}

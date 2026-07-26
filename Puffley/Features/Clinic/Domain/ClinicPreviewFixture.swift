#if DEBUG
import Foundation

/// A real consultation, for previews, tests and the offline demo path.
///
/// **These are not invented strings.** The transcript below is the actual diarised
/// output of ElevenLabs Scribe on a recorded consultation, kept verbatim — including
/// "Puffly", which is how speech-to-text hears the app's name. Writing a tidier
/// fixture by hand would quietly make every quote a perfect substring of a perfectly
/// punctuated sentence, and the grounding check would then be tested against
/// conditions it never meets in a clinic.
///
/// DEBUG-only. A release build has no fixture path.
public enum ClinicPreviewFixture {

    public static let transcript = ConsultationTranscript(turns: [
        .init(id: "turn_0", speaker: .clinician,
              text: "Right. Come in. Take a seat. So how have things been since we last spoke about the vaping?",
              startSeconds: 0.12, endSeconds: 5.2),
        .init(id: "turn_1", speaker: .patient,
              text: "Not brilliant, if I am honest. After work is definitely when I struggle the most. I get in the door, and it is the first thing I reach for.",
              startSeconds: 5.52, endSeconds: 15.1),
        .init(id: "turn_2", speaker: .clinician,
              text: "That is really common. And weekends, are they any different?",
              startSeconds: 15.42, endSeconds: 18.5),
        .init(id: "turn_3", speaker: .patient,
              text: "Weekends are fine, actually. It is really just that bit between finishing work and eating dinner.",
              startSeconds: 18.86, endSeconds: 24.6),
        .init(id: "turn_4", speaker: .clinician,
              text: "Okay, so what would you like to aim for between now and when I see you next?",
              startSeconds: 24.90, endSeconds: 29.2),
        .init(id: "turn_5", speaker: .patient,
              text: "I would like to get down to under five a day. I am on about 15 at the moment.",
              startSeconds: 29.58, endSeconds: 34.5),
        .init(id: "turn_6", speaker: .clinician,
              text: "That is a sensible target. Let's have Puffly support you at that point in the evening and get you to hold off for 10 minutes before you reach for it. Sometimes just walking round the block is enough.",
              startSeconds: 34.88, endSeconds: 46.7),
        .init(id: "turn_7", speaker: .patient,
              text: "Yeah, I could try that. Should I start on the nicotine patches as well?",
              startSeconds: 47.02, endSeconds: 51.4),
        .init(id: "turn_8", speaker: .clinician,
              text: "Let's park the patches for now. I would rather you did not ask the app about medication at all. Bring anything like that to me, and if you have three bad days in a row, book in to see me sooner rather than waiting.",
              startSeconds: 51.74, endSeconds: 64.0),
        .init(id: "turn_9", speaker: .patient,
              text: "Okay, that makes sense.", startSeconds: 64.36, endSeconds: 65.5),
        .init(id: "turn_10", speaker: .clinician,
              text: "Good. I will see you again in four weeks.", startSeconds: 65.78, endSeconds: 68.2),
    ], durationSeconds: 68.2)

    public static let citation = EvidenceCitation(
        turnID: "turn_1", speaker: .patient,
        quote: "After work is definitely when I struggle the most",
        atSeconds: 5.52
    )

    /// The draft this consultation actually produces. Every quote here was returned by
    /// the live extractor and passes `ConsultationGrounding` unchanged — a fixture that
    /// could not survive the app's own check would be a fixture that proves nothing.
    public static func draft(clinician: String = "Dr Amara Chen",
                             patient: String = "Sam") -> ConsultationDraft {
        ConsultationDraft(
            patientFirstName: patient,
            clinicianDisplayName: clinician,
            goal: .init(
                text: "Get down to under five a day",
                evidence: [.init(turnID: "turn_5", speaker: .patient,
                                 quote: "I would like to get down to under five a day", atSeconds: 29.58)],
                confidence: .high
            ),
            triggers: [
                .init(text: "Just after finishing work, before dinner",
                      evidence: [
                        .init(turnID: "turn_1", speaker: .patient,
                              quote: "After work is definitely when I struggle the most", atSeconds: 5.52),
                        .init(turnID: "turn_3", speaker: .patient,
                              quote: "It is really just that bit between finishing work and eating dinner", atSeconds: 18.86),
                      ],
                      confidence: .high),
            ],
            interventions: [
                .init(item: .init(text: "Hold off for 10 minutes before reaching for it",
                                  evidence: [.init(turnID: "turn_6", speaker: .clinician,
                                                   quote: "get you to hold off for 10 minutes before you reach for it",
                                                   atSeconds: 34.88)],
                                  confidence: .high),
                      kind: .delay),
                .init(item: .init(text: "Try walking round the block instead",
                                  evidence: [.init(turnID: "turn_6", speaker: .clinician,
                                                   quote: "Sometimes just walking round the block is enough",
                                                   atSeconds: 34.88)],
                                  confidence: .medium),
                      kind: .walk),
            ],
            prohibitions: [
                .init(topic: .medication,
                      item: .init(text: "Medicines, patches and strengths",
                                  evidence: [.init(turnID: "turn_8", speaker: .clinician,
                                                   quote: "I would rather you did not ask the app about medication at all",
                                                   atSeconds: 51.74)],
                                  confidence: .high)),
            ],
            escalations: [
                .init(action: .bookAppointment,
                      item: .init(text: "If you have three bad days in a row",
                                  evidence: [.init(turnID: "turn_8", speaker: .clinician,
                                                   quote: "if you have three bad days in a row, book in to see me",
                                                   atSeconds: 51.74)],
                                  confidence: .high)),
            ],
            reviewDate: Calendar.current.date(byAdding: .day, value: 28, to: Date()),
            patientSummary: "You've agreed to aim for under five a day, focusing on that stretch after work before dinner. When it hits, try holding off for ten minutes, or a short walk round the block. If you have three tough days in a row, book in sooner rather than waiting.",
            uncertainties: [],
            overallConfidence: .high,
            // Both numbers are genuinely in turn_5 — "I would like to get down to under
            // five a day. I am on about 15 at the moment." — so the fixture exercises
            // the real grounding path rather than asserting against invented quotes.
            // The rate is deliberately absent: it is what the pace question asks for.
            taper: .init(
                currentPerDay: .init(value: 15, source: "I am on about 15 at the moment"),
                targetPerDay: .init(value: 5, source: "I would like to get down to under five a day")),
            transcript: transcript
        )
    }

    /// The same consultation as heard by a recording that could not separate the two
    /// voices — one microphone too far from the patient, a solo test recording, or a
    /// room with a third person in it.
    ///
    /// Built by stripping the speakers off the real transcript and off every citation,
    /// so the quotes are the same verbatim strings the live extractor returned and
    /// still pass `ConsultationGrounding`. What changes is only the *name* on them,
    /// which is exactly what the feature must survive losing.
    public static func unattributedDraft(clinician: String = "Dr Amara Chen",
                                         patient: String = "Sam") -> ConsultationDraft {
        let anonymous = ConsultationTranscript(
            turns: transcript.turns.map {
                .init(id: $0.id, speaker: .unknown, text: $0.text,
                      startSeconds: $0.startSeconds, endSeconds: $0.endSeconds)
            },
            durationSeconds: transcript.durationSeconds)

        func strip(_ item: ConsultationDraft.DraftItem) -> ConsultationDraft.DraftItem {
            .init(id: item.id, text: item.text, extractedText: item.extractedText,
                  evidence: item.evidence.map {
                      EvidenceCitation(turnID: $0.turnID, speaker: .unknown,
                                       quote: $0.quote, atSeconds: $0.atSeconds)
                  },
                  isRemoved: item.isRemoved, isClinicianAuthored: item.isClinicianAuthored,
                  confidence: item.confidence)
        }

        let full = draft(clinician: clinician, patient: patient)
        return ConsultationDraft(
            patientFirstName: full.patientFirstName,
            clinicianDisplayName: full.clinicianDisplayName,
            goal: strip(full.goal),
            triggers: full.triggers.map(strip),
            interventions: full.interventions.map { .init(item: strip($0.item), kind: $0.kind) },
            prohibitions: full.prohibitions.map { .init(topic: $0.topic, item: strip($0.item)) },
            escalations: full.escalations.map { .init(action: $0.action, item: strip($0.item)) },
            reviewDate: full.reviewDate,
            patientSummary: full.patientSummary,
            uncertainties: full.uncertainties,
            overallConfidence: .low,
            transcript: anonymous)
    }

    /// The clarification path: the same consultation with the closing "four weeks"
    /// never said, which is the commonest genuinely-missing field in a real
    /// appointment.
    /// Two questions, deliberately — the server may return one or two, and the
    /// **second** is where the conversation broke on a real device: it stalled on
    /// "Puffley is asking…" forever, because the recorder had by then deactivated the
    /// shared audio session and playback silently never completed. A one-question
    /// fixture cannot reach that path at all, which is exactly why the bug shipped.
    public static let clarificationQuestions = [
        ClarificationQuestion(
            id: "review",
            question: "I couldn't tell when you'd like this reviewed.",
            why: "No timeframe was mentioned before the consultation ended.",
            options: ["2 weeks", "4 weeks", "8 weeks", "3 months"]
        ),
        ClarificationQuestion(
            id: "breaks",
            question: "Did you mean every work break, or just the afternoon ones?",
            why: "\u{201C}Breaks\u{201D} could have meant either.",
            options: ["Every break", "Afternoons only"]
        ),
    ]

    /// A draft with problems, for exercising the review screen's harder states: an
    /// item the clinician has edited, one they removed, a low-confidence reading, and
    /// a live uncertainty note.
    public static func messyDraft() -> ConsultationDraft {
        var draft = self.draft()
        draft.triggers.append(
            .init(text: "Stressful days",
                  evidence: [.init(turnID: "turn_1", speaker: .patient,
                                   quote: "Not brilliant, if I am honest", atSeconds: 5.52)],
                  isRemoved: true,
                  confidence: .low)
        )
        draft.goal = draft.goal.edited(to: "Get down to five a day or fewer")
        draft.uncertainties = ["Whether weekends should count towards the target"]
        draft.overallConfidence = .medium
        return draft
    }
}
#endif

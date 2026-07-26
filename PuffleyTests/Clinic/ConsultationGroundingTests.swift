import XCTest
@testable import Puffley

/// The claim this whole feature makes: **every item in a plan is traceable to words
/// somebody actually said.**
///
/// The server checks it first and this is the second gate, run on the device against
/// the transcript the device holds. These tests are the second gate's proof. They are
/// grouped by the four ways a citation can be false — invented, paraphrased, stitched,
/// or misattributed — plus the ways a *genuine* quote can look different from the
/// transcript and must still pass.
///
/// The transcript is real ElevenLabs Scribe output (`ClinicPreviewFixture`), including
/// its mishearing of "Puffley" as "Puffly". A hand-written fixture would quietly test
/// the check against tidier conditions than it ever meets.
final class ConsultationGroundingTests: XCTestCase {

    private var transcript: ConsultationTranscript { ClinicPreviewFixture.transcript }

    // MARK: - A quote must be REAL

    func testAGenuineDraftSurvivesUntouched() {
        let report = ConsultationGrounding.ground(ClinicPreviewFixture.draft())
        XCTAssertTrue(report.isFullyGrounded, "the live extractor's own output must pass its own check")
        XCTAssertEqual(report.draft.triggers.count, 1)
        XCTAssertEqual(report.draft.interventions.count, 2)
        XCTAssertEqual(report.draft.escalations.count, 1)
    }

    func testAnInventedQuoteDropsTheItem() {
        let report = ground(trigger: quote("I have decided to quit completely today", by: .patient))
        XCTAssertTrue(report.draft.triggers.isEmpty, "an item nobody said must not reach the plan")
        XCTAssertEqual(report.dropped.first?.reason, .quoteNotFound)
    }

    /// The same meaning in different words is still not what was said.
    func testAParaphraseDropsTheItem() {
        let report = ground(trigger: quote("I want to reduce to fewer than five per day", by: .patient))
        XCTAssertEqual(report.dropped.first?.reason, .quoteNotFound)
    }

    /// Both halves are real and both are in `turn_5` — but not adjacent. This is the
    /// failure a "are these words present?" check would wave through, and it is the
    /// most plausible-sounding kind of fabrication.
    func testAStitchedTogetherQuoteDropsTheItem() {
        let report = ground(trigger: quote("I would like to get down to under five a day at the moment",
                                           by: .patient, turn: "turn_5"))
        XCTAssertEqual(report.dropped.first?.reason, .quoteNotFound)
    }

    func testAQuoteTooShortToVerifyDropsTheItem() {
        let report = ground(trigger: quote("work", by: .patient))
        XCTAssertEqual(report.dropped.first?.reason, .quoteTooShort)
    }

    func testAnItemWithNoEvidenceAtAllIsDropped() {
        var draft = ClinicPreviewFixture.draft()
        draft.triggers = [.init(text: "Stress at work", evidence: [])]
        let report = ConsultationGrounding.ground(draft)
        XCTAssertTrue(report.draft.triggers.isEmpty)
        XCTAssertEqual(report.dropped.first?.reason, .noEvidence)
    }

    // MARK: - A quote must be from the RIGHT PERSON
    //
    // The worst error available: real words, wrong mouth. It would put the clinician's
    // authority behind the patient's words, or the reverse, and only the speaker check
    // catches it.

    func testThePatientsWordsAttributedToTheClinicianAreDropped() {
        let report = ground(trigger: quote("I would like to get down to under five a day",
                                           by: .clinician, turn: "turn_5"))
        XCTAssertEqual(report.dropped.first?.reason, .wrongSpeaker,
                       "a misattribution is reported as one, not as a missing quote")
    }

    func testTheClinicianWordsAttributedToThePatientAreDropped() {
        let report = ground(trigger: quote("Sometimes just walking round the block is enough",
                                           by: .patient, turn: "turn_6"))
        XCTAssertEqual(report.dropped.first?.reason, .wrongSpeaker)
    }

    /// A real quote from the right speaker but citing the wrong turn still passes:
    /// turn boundaries are an artefact of how words were folded, not of what was said.
    /// The speaker attribution is deliberately NOT relaxed with it.
    func testARealQuoteCitingTheWrongTurnStillHoldsIfTheSpeakerIsRight() {
        let report = ground(trigger: quote("I would like to get down to under five a day",
                                           by: .patient, turn: "turn_1"))
        XCTAssertTrue(report.isFullyGrounded, "a re-folded turn boundary must not reject a real quote")
    }

    // MARK: - Every citation must hold, not merely one

    /// An item citing one real quote and one invented one is not two-thirds true — the
    /// invented half is exactly what a reader would find most persuasive.
    func testOneBadCitationDropsTheItemEvenWhenAnotherIsGood() {
        var draft = ClinicPreviewFixture.draft()
        draft.triggers = [.init(text: "After work", evidence: [
            .init(turnID: "turn_1", speaker: .patient,
                  quote: "After work is definitely when I struggle the most", atSeconds: 5.52),
            .init(turnID: "turn_1", speaker: .patient,
                  quote: "and I have already booked a hypnotherapist", atSeconds: 5.52),
        ])]
        let report = ConsultationGrounding.ground(draft)
        XCTAssertTrue(report.draft.triggers.isEmpty, "one invented citation is enough to drop the item")
    }

    // MARK: - Genuine variation must still PASS
    //
    // A check that rejects real speech-to-text variation is one clinicians route
    // around, so these matter as much as the rejections.

    func testCaseAndPunctuationVariationStillHolds() {
        let report = ground(trigger: quote("after work IS definitely, when i struggle the most",
                                           by: .patient, turn: "turn_1"))
        XCTAssertTrue(report.isFullyGrounded)
    }

    func testCurlyApostrophesStillHold() {
        let report = ground(trigger: quote("Let\u{2019}s park the patches for now",
                                           by: .clinician, turn: "turn_8"))
        XCTAssertTrue(report.isFullyGrounded)
    }

    // MARK: - What the clinician writes needs no evidence

    /// The clinician is the authority, so their own typing is grounded by definition.
    /// It must not be dropped for lacking a quote, and it must not be given one.
    func testAClinicianAuthoredItemNeedsNoEvidence() {
        var draft = ClinicPreviewFixture.draft()
        draft.triggers = [.init(text: "Driving home", isClinicianAuthored: true)]
        let report = ConsultationGrounding.ground(draft)
        XCTAssertEqual(report.draft.triggers.count, 1, "a clinician's own words are not the AI's to refuse")
        XCTAssertTrue(report.isFullyGrounded)
    }

    // MARK: - The goal is emptied, never deleted

    /// A plan needs a goal, so a failing goal becomes an empty clinician-authored one
    /// — which the review screen renders as a prompt to type. Deleting it would leave
    /// a draft that silently has no goal at all.
    func testAnUngroundedGoalIsEmptiedRatherThanRemoved() {
        var draft = ClinicPreviewFixture.draft()
        draft.goal = .init(text: "Quit entirely by Friday",
                           evidence: [.init(turnID: "turn_5", speaker: .patient,
                                            quote: "I will quit entirely by Friday", atSeconds: 29.58)])
        let report = ConsultationGrounding.ground(draft)
        XCTAssertTrue(report.draft.goal.text.isEmpty, "the goal is cleared for the clinician to write")
        XCTAssertTrue(report.draft.goal.isClinicianAuthored)
        XCTAssertEqual(report.dropped.first?.reason, .quoteNotFound, "and the drop is still reported")
    }

    // MARK: - A drop is always reported

    /// An item vanishing without explanation is the opacity this feature exists to
    /// remove, so every drop carries the text and a reason a clinician can act on.
    func testEveryDropIsReportedWithItsTextAndAReason() {
        let report = ground(trigger: quote("I have decided to quit completely today", by: .patient))
        XCTAssertEqual(report.dropped.count, 1)
        XCTAssertEqual(report.dropped.first?.text, "A trigger")
        XCTAssertFalse(report.dropped.first?.reason.explanation.isEmpty ?? true)
    }

    // MARK: - Normalisation matches the server's

    /// `ConsultationTranscript.normalised` and the server's `norm()` must not drift: a
    /// quote that passed one gate and failed the other would look like the model
    /// misbehaving rather than like a normaliser mismatch.
    func testNormalisationFoldsExactlyWhatTheServerFolds() {
        XCTAssertEqual(ConsultationTranscript.normalised("It\u{2019}s   the FIRST thing, really."),
                       "it's the first thing really")
        XCTAssertEqual(ConsultationTranscript.normalised("  Hello,\n\nthere!  "), "hello there")
        // Digits survive: "under five a day" and "10 minutes" both carry meaning.
        XCTAssertEqual(ConsultationTranscript.normalised("hold off 10 minutes"), "hold off 10 minutes")
    }

    // MARK: - Helpers

    private func quote(_ text: String, by speaker: ConsultationTranscript.Speaker,
                       turn: String = "turn_1") -> EvidenceCitation {
        EvidenceCitation(turnID: turn, speaker: speaker, quote: text, atSeconds: 0)
    }

    /// A draft whose single trigger carries exactly the citation under test.
    private func ground(trigger citation: EvidenceCitation) -> ConsultationGrounding.GroundingReport {
        var draft = ClinicPreviewFixture.draft()
        draft.triggers = [.init(text: "A trigger", evidence: [citation])]
        return ConsultationGrounding.ground(draft)
    }
}

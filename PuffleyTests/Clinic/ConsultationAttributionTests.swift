import XCTest
@testable import Puffley

/// What happens when the recording could not establish **who was speaking**.
///
/// A consultation with one audible voice — a solo recording, a patient who barely
/// speaks, a phone on the wrong side of a desk — produces a transcript whose every
/// turn is `unknown`. The feature's promise is that Puffley never invents a speaker,
/// so the only honest options are to refuse the consultation outright or to produce a
/// plan whose evidence carries no name and require a human to vouch for it. This suite
/// is the proof that it does the second, and that doing so cost none of the guarantees.
///
/// The failure this replaced: the extraction schema offered only `clinician|patient`,
/// so an all-`unknown` transcript forced the model to guess a speaker and the grounding
/// check then rejected every guess. Nothing was saveable, and the clinician saw a wall
/// of validator text.
@MainActor
final class ConsultationAttributionTests: XCTestCase {

    // MARK: - Reading the recording

    func testATwoVoiceConsultationIsIdentified() {
        let transcript = ClinicPreviewFixture.transcript
        XCTAssertEqual(transcript.attribution, .identified)
        XCTAssertFalse(transcript.requiresAttributionVerification)
    }

    func testAOneVoiceConsultationIsUnattributed() {
        XCTAssertEqual(unattributedTranscript().attribution, .unattributed)
        XCTAssertTrue(unattributedTranscript().requiresAttributionVerification)
    }

    /// A third person in the room, or a stretch of people talking over each other.
    /// Treated as needing verification: the unnamed stretch is exactly where a wrong
    /// assumption would hide, so "mostly identified" is not good enough.
    func testAMixedConsultationIsPartialAndStillNeedsVerification() {
        let transcript = ConsultationTranscript(turns: [
            .init(id: "turn_0", speaker: .clinician, text: "How have things been?", startSeconds: 0, endSeconds: 2),
            .init(id: "turn_1", speaker: .unknown, text: "Not great after work if I am honest.", startSeconds: 2, endSeconds: 5),
        ], durationSeconds: 5)
        XCTAssertEqual(transcript.attribution, .partial)
        XCTAssertTrue(transcript.requiresAttributionVerification)
    }

    /// A hand-written plan has no transcript at all. Nothing was misattributed because
    /// nothing was attributed — the clinician typed it, and they are the authority — so
    /// it must NOT be asked to vouch for an extraction that never happened.
    ///
    /// This is the case the first version of the gate got wrong: it treated "no turns"
    /// as unattributed and blocked approval of a plan containing no AI output at all.
    func testAHandWrittenPlanNeedsNoAttributionConfirmation() {
        let empty = ConsultationTranscript(turns: [], durationSeconds: 0)
        XCTAssertEqual(empty.attribution, .identified)
        XCTAssertFalse(empty.requiresAttributionVerification)

        let typed = ConsultationDraft(
            patientFirstName: "Sam", clinicianDisplayName: "Dr Chen",
            goal: .init(text: "Cut down to ten a day", isClinicianAuthored: true),
            transcript: empty)
        XCTAssertFalse(typed.needsAttributionConfirmation)
        XCTAssertTrue(typed.isApprovable)
    }

    /// A recording that captured only silence is the same shape as a hand-written
    /// plan: no speech, so nothing to attribute.
    func testARecordingOfSilenceCarriesNothingToVerify() {
        let transcript = ConsultationTranscript(turns: [
            .init(id: "turn_0", speaker: .clinician, text: "   ", startSeconds: 0, endSeconds: 1),
        ], durationSeconds: 1)
        XCTAssertEqual(transcript.attribution, .identified)
        XCTAssertFalse(transcript.requiresAttributionVerification)
    }

    // MARK: - The draft survives

    /// The headline behaviour: a one-voice consultation still yields a usable draft.
    func testAnUnattributedConsultationStillProducesAGroundedDraft() {
        let report = ConsultationGrounding.ground(unattributedDraft())
        XCTAssertTrue(report.isFullyGrounded, "unattributed evidence is still real evidence")
        XCTAssertEqual(report.draft.triggers.count, 1)
        XCTAssertFalse(report.draft.goal.text.isEmpty)
    }

    /// Requirement: affected evidence reads as "Unattributed" rather than silently
    /// borrowing a name.
    func testUnattributedEvidenceIsLabelledAsSuch() {
        XCTAssertEqual(ConsultationTranscript.Speaker.unknown.label, "Unattributed")
        let citation = unattributedDraft().goal.evidence.first
        XCTAssertEqual(citation?.speaker, .unknown)
    }

    // MARK: - The guarantee that must not have moved

    /// Naming a speaker the recording never established is still refused, and still
    /// reported as the serious failure it is.
    func testClaimingASpeakerTheRecordingNeverEstablishedIsStillRefused() {
        var draft = unattributedDraft()
        draft.triggers = [.init(text: "After work", evidence: [
            EvidenceCitation(turnID: "turn_1", speaker: .patient,
                             quote: "the drive home after a late shift", atSeconds: 3),
        ])]
        let report = ConsultationGrounding.ground(draft)
        XCTAssertTrue(report.draft.triggers.isEmpty, "a guessed speaker must not reach the plan")
        XCTAssertEqual(report.dropped.first?.reason, .wrongSpeaker)
    }

    /// Relaxing the speaker rule must not have relaxed the quote rule.
    func testAnInventedQuoteIsStillRefusedWhenUnattributed() {
        var draft = unattributedDraft()
        draft.triggers = [.init(text: "Invented", evidence: [
            EvidenceCitation(turnID: "turn_1", speaker: .unknown,
                             quote: "something nobody in this room said", atSeconds: 3),
        ])]
        let report = ConsultationGrounding.ground(draft)
        XCTAssertTrue(report.draft.triggers.isEmpty)
        XCTAssertEqual(report.dropped.first?.reason, .quoteNotFound)
    }

    // MARK: - Approval requires a human

    /// The core of the design: the plan is held until the clinician vouches for it.
    func testAnUnattributedDraftIsNotApprovableUntilConfirmed() {
        var draft = unattributedDraft()
        XCTAssertTrue(draft.needsAttributionConfirmation)
        XCTAssertFalse(draft.isApprovable, "attribution nobody vouched for must not become a plan")

        draft.attributionConfirmed = true
        XCTAssertFalse(draft.needsAttributionConfirmation)
        XCTAssertTrue(draft.isApprovable)
    }

    /// The existing two-speaker flow is untouched — no new tap, no new gate.
    func testAnIdentifiedDraftIsApprovableWithoutAnyConfirmation() {
        let draft = ClinicPreviewFixture.draft()
        XCTAssertFalse(draft.needsAttributionConfirmation)
        XCTAssertTrue(draft.isApprovable)
        XCTAssertFalse(draft.attributionConfirmed, "nothing should have been confirmed on its behalf")
    }

    /// Confirming attribution vouches for who spoke; it does not conjure a goal.
    func testConfirmingAttributionDoesNotBypassTheGoalRequirement() {
        var draft = unattributedDraft()
        draft.attributionConfirmed = true
        draft.goal = .init(text: "  ", isClinicianAuthored: true)
        XCTAssertFalse(draft.isApprovable)
    }

    // MARK: - The gate holds the whole flow, not just a button

    /// End to end: an unattributed consultation cannot leave the review screen until
    /// the clinician confirms, and moves on normally once they do. Asserted on the
    /// session rather than the draft, because a disabled button is a courtesy — the
    /// state machine refusing to advance is the actual guarantee.
    func testTheSessionWillNotLeaveReviewUntilAttributionIsConfirmed() {
        let session = ClinicSessionState(clinicianName: "Dr Chen")
        session.seed(.review, draft: ClinicPreviewFixture.unattributedDraft())

        session.presentToPatient()
        XCTAssertEqual(session.phase, .review, "an unvouched-for attribution must not reach the patient")

        session.update { $0.attributionConfirmed = true }
        session.presentToPatient()
        XCTAssertEqual(session.phase, .patientVerification, "and proceeds normally once confirmed")
    }

    /// The two-voice path is untouched: straight through, no extra tap.
    func testAnIdentifiedConsultationPassesStraightThrough() {
        let session = ClinicSessionState(clinicianName: "Dr Chen")
        session.seed(.review, draft: ClinicPreviewFixture.draft())
        session.presentToPatient()
        XCTAssertEqual(session.phase, .patientVerification)
    }

    /// The fixture is only useful if it is genuinely grounded — quotes intact, names
    /// stripped. A fixture that failed the app's own check would prove nothing.
    func testTheUnattributedFixtureIsRealGroundedEvidence() {
        let draft = ClinicPreviewFixture.unattributedDraft()
        XCTAssertEqual(draft.transcript.attribution, .unattributed)
        XCTAssertTrue(ConsultationGrounding.ground(draft).isFullyGrounded)
        XCTAssertTrue(draft.allEvidence.allSatisfy { $0.speaker == .unknown })
        XCTAssertFalse(draft.allEvidence.isEmpty)
    }

    // MARK: - Helpers

    private func unattributedTranscript() -> ConsultationTranscript {
        ConsultationTranscript(turns: [
            .init(id: "turn_0", speaker: .unknown,
                  text: "Lets aim to get you down to about five a day.", startSeconds: 0, endSeconds: 3),
            .init(id: "turn_1", speaker: .unknown,
                  text: "The drive home after a late shift is the worst one.", startSeconds: 3, endSeconds: 6),
        ], durationSeconds: 6)
    }

    /// A draft shaped exactly as the extractor now returns one for a one-voice
    /// recording: real quotes, no names.
    private func unattributedDraft() -> ConsultationDraft {
        let transcript = unattributedTranscript()
        return ConsultationDraft(
            patientFirstName: "Sam",
            clinicianDisplayName: "Dr Chen",
            goal: .init(text: "Get down to about five a day", evidence: [
                EvidenceCitation(turnID: "turn_0", speaker: .unknown,
                                 quote: "down to about five a day", atSeconds: 0),
            ]),
            triggers: [.init(text: "The drive home", evidence: [
                EvidenceCitation(turnID: "turn_1", speaker: .unknown,
                                 quote: "the drive home after a late shift", atSeconds: 3),
            ])],
            transcript: transcript)
    }
}

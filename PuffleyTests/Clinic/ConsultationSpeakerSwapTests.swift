import XCTest
@testable import Puffley

/// Correcting a wrong speaker split.
///
/// `mapSpeakers` decides which voice is the clinician by **who spoke first**. That is
/// the best signal available without voice enrolment, and it is still a guess — a
/// patient who opens with "sorry I'm late" inverts the whole consultation. Without a
/// correction, a wrong guess is unfixable and every citation on the draft names the
/// wrong person.
///
/// The correction is deliberately *global*. A clinician may say "you have us the wrong
/// way round"; they may not say "this particular sentence was mine", because per-quote
/// reassignment would let someone hand-assemble an attribution the recording does not
/// support — the exact forgery the evidence check exists to prevent.
@MainActor
final class ConsultationSpeakerSwapTests: XCTestCase {

    // MARK: - When it is offered

    func testSwapIsOfferedForATwoVoiceConsultation() {
        XCTAssertTrue(ClinicPreviewFixture.draft().canSwapSpeakers)
    }

    /// Nothing to exchange, and offering it would imply Puffley knows a split it has
    /// already said it could not make.
    func testSwapIsNotOfferedWhenNobodyWasIdentified() {
        XCTAssertFalse(ClinicPreviewFixture.unattributedDraft().canSwapSpeakers)
    }

    func testSwapIsNotOfferedForAPartiallyIdentifiedConsultation() {
        let draft = ConsultationDraft(
            patientFirstName: "Sam", clinicianDisplayName: "Dr Chen",
            goal: .init(text: "Five a day"),
            transcript: ConsultationTranscript(turns: [
                .init(id: "turn_0", speaker: .clinician, text: "How have things been?", startSeconds: 0, endSeconds: 2),
                .init(id: "turn_1", speaker: .unknown, text: "Not great after work.", startSeconds: 2, endSeconds: 4),
            ], durationSeconds: 4))
        XCTAssertFalse(draft.canSwapSpeakers)
    }

    func testSwapIsNotOfferedForAHandWrittenPlan() {
        let typed = ConsultationDraft(
            patientFirstName: "Sam", clinicianDisplayName: "Dr Chen",
            goal: .init(text: "Cut down to ten a day", isClinicianAuthored: true),
            transcript: ConsultationTranscript(turns: [], durationSeconds: 0))
        XCTAssertFalse(typed.canSwapSpeakers, "there is no recording to have got the wrong way round")
    }

    /// A recording where diarisation named every turn the same person has no second
    /// voice, so there is nothing to exchange — and swapping would silently reassign
    /// the whole consultation to someone who was never heard. `attribution` calls this
    /// `.identified` (nothing was misattributed), which is exactly why the swap asks a
    /// different question.
    func testSwapIsNotOfferedWhenOnlyOneVoiceWasNamed() {
        let oneSided = ConsultationTranscript(turns: [
            .init(id: "turn_0", speaker: .clinician, text: "How have things been?", startSeconds: 0, endSeconds: 2),
            .init(id: "turn_1", speaker: .clinician, text: "And weekends?", startSeconds: 2, endSeconds: 4),
        ], durationSeconds: 4)
        XCTAssertEqual(oneSided.attribution, .identified)
        XCTAssertFalse(oneSided.hasTwoIdentifiedSpeakers)

        let draft = ConsultationDraft(
            patientFirstName: "Sam", clinicianDisplayName: "Dr Chen",
            goal: .init(text: "Five a day"), transcript: oneSided)
        XCTAssertFalse(draft.canSwapSpeakers)
    }

    // MARK: - What it changes

    func testEverySpeakerInTheTranscriptIsExchanged() {
        let original = ClinicPreviewFixture.transcript
        let swapped = original.swappingSpeakers()
        XCTAssertEqual(swapped.turns.count, original.turns.count)
        for (before, after) in zip(original.turns, swapped.turns) {
            XCTAssertEqual(after.speaker, before.speaker.swapped)
        }
        XCTAssertEqual(swapped.attribution, .identified, "it is still a two-voice recording")
    }

    func testEveryCitationOnTheDraftIsExchanged() {
        let original = ClinicPreviewFixture.draft()
        let swapped = original.swappingSpeakers()
        let before = original.allEvidence
        let after = swapped.allEvidence
        XCTAssertFalse(before.isEmpty)
        XCTAssertEqual(after.count, before.count)
        for (b, a) in zip(before, after) {
            XCTAssertEqual(a.speaker, b.speaker.swapped)
        }
    }

    /// The whole point: after a swap the draft is still grounded. Swapping the
    /// transcript without the citations — or the reverse — would turn every citation
    /// into a `wrongSpeaker` failure and empty the plan.
    func testTheDraftStaysFullyGroundedAcrossASwap() {
        let report = ConsultationGrounding.ground(ClinicPreviewFixture.draft().swappingSpeakers())
        XCTAssertTrue(report.isFullyGrounded, "a swap must not invalidate the evidence it renames")
        XCTAssertTrue(report.dropped.isEmpty)
    }

    // MARK: - What it must NOT change

    func testQuotesTimestampsTurnsAndOrderAreUntouched() {
        let original = ClinicPreviewFixture.draft()
        let swapped = original.swappingSpeakers()

        for (b, a) in zip(original.transcript.turns, swapped.transcript.turns) {
            XCTAssertEqual(a.id, b.id)
            XCTAssertEqual(a.text, b.text, "the words are a record of the recording")
            XCTAssertEqual(a.startSeconds, b.startSeconds)
            XCTAssertEqual(a.endSeconds, b.endSeconds)
        }
        XCTAssertEqual(swapped.transcript.durationSeconds, original.transcript.durationSeconds)

        for (b, a) in zip(original.allEvidence, swapped.allEvidence) {
            XCTAssertEqual(a.id, b.id, "a renamed citation is the same citation")
            XCTAssertEqual(a.turnID, b.turnID)
            XCTAssertEqual(a.quote, b.quote)
            XCTAssertEqual(a.atSeconds, b.atSeconds)
        }
    }

    /// A clinician fixing who spoke is not withdrawing their edits.
    func testEditsRemovalsAndClinicianAuthorshipSurvive() {
        var draft = ClinicPreviewFixture.draft()
        draft.goal = draft.goal.edited(to: "Under four a day")
        draft.triggers[0].isRemoved = true
        let swapped = draft.swappingSpeakers()

        XCTAssertEqual(swapped.goal.text, "Under four a day")
        XCTAssertTrue(swapped.goal.isEdited)
        XCTAssertTrue(swapped.triggers[0].isRemoved)
        XCTAssertEqual(swapped.goal.id, draft.goal.id, "identity is preserved so rows are not rebuilt")
    }

    func testPlanContentAndClinicianDetailsAreUntouched() {
        let original = ClinicPreviewFixture.draft()
        let swapped = original.swappingSpeakers()
        XCTAssertEqual(swapped.clinicianDisplayName, original.clinicianDisplayName)
        XCTAssertEqual(swapped.patientFirstName, original.patientFirstName)
        XCTAssertEqual(swapped.patientSummary, original.patientSummary)
        XCTAssertEqual(swapped.reviewDate, original.reviewDate)
        XCTAssertEqual(swapped.interventions.map(\.kind), original.interventions.map(\.kind))
        XCTAssertEqual(swapped.prohibitions.map(\.topic), original.prohibitions.map(\.topic))
        XCTAssertEqual(swapped.escalations.map(\.action), original.escalations.map(\.action))
    }

    /// `unknown` is not one of the two voices being exchanged. Promoting it would
    /// invent precisely the attribution a swap exists to correct.
    func testUnknownIsNeverPromotedToANamedSpeaker() {
        XCTAssertEqual(ConsultationTranscript.Speaker.unknown.swapped, .unknown)
        let swapped = ClinicPreviewFixture.unattributedDraft().swappingSpeakers()
        XCTAssertTrue(swapped.allEvidence.allSatisfy { $0.speaker == .unknown })
        XCTAssertTrue(swapped.transcript.turns.allSatisfy { $0.speaker == .unknown })
    }

    /// Twice is the identity. Proves the operation is a true involution rather than
    /// something that degrades a little each time it is applied.
    func testSwappingTwiceRestoresTheOriginal() {
        let original = ClinicPreviewFixture.draft()
        let round = original.swappingSpeakers().swappingSpeakers()
        XCTAssertEqual(round.transcript, original.transcript)
        XCTAssertEqual(round.allEvidence, original.allEvidence)
    }

    // MARK: - Through the session

    func testSwappingThroughTheSessionUpdatesBothCopiesOfTheTranscript() {
        let session = ClinicSessionState(clinicianName: "Dr Chen")
        session.seed(.review, draft: ClinicPreviewFixture.draft())
        let before = session.draft?.goal.evidence.first?.speaker

        session.swapSpeakers()

        XCTAssertEqual(session.draft?.goal.evidence.first?.speaker, before?.swapped)
        // The sheet's copy and the draft's copy must describe the same recording.
        XCTAssertEqual(session.transcript, session.draft?.transcript)
        XCTAssertTrue(session.droppedItems.isEmpty, "a swap must not drop anything")
    }

    func testTheDraftIsStillApprovableAfterASwap() {
        let session = ClinicSessionState(clinicianName: "Dr Chen")
        session.seed(.review, draft: ClinicPreviewFixture.draft())
        session.swapSpeakers()
        XCTAssertEqual(session.draft?.includedItemCount, ClinicPreviewFixture.draft().includedItemCount)
        session.presentToPatient()
        XCTAssertEqual(session.phase, .patientVerification)
    }

    /// Past review the patient has verified a specific document. Re-attributing it
    /// afterwards would make their confirmation about something they never saw.
    func testSwapIsRefusedOnceThePatientHasBeenShownTheDraft() {
        let session = ClinicSessionState(clinicianName: "Dr Chen")
        session.seed(.patientVerification, draft: ClinicPreviewFixture.draft())
        let before = session.draft?.allEvidence

        session.swapSpeakers()

        XCTAssertEqual(session.draft?.allEvidence, before, "nothing may change after the patient has seen it")
        XCTAssertEqual(session.phase, .patientVerification)
    }

    func testSwapIsRefusedWhenNobodyWasIdentified() {
        let session = ClinicSessionState(clinicianName: "Dr Chen")
        session.seed(.review, draft: ClinicPreviewFixture.unattributedDraft())
        session.swapSpeakers()
        XCTAssertTrue(session.draft?.allEvidence.allSatisfy { $0.speaker == .unknown } ?? false)
    }

    /// A swap corrects who spoke; it does not vouch for an attribution the recording
    /// never made, so it must not satisfy the unattributed gate.
    func testSwappingDoesNotSatisfyTheAttributionConfirmationGate() {
        let session = ClinicSessionState(clinicianName: "Dr Chen")
        session.seed(.review, draft: ClinicPreviewFixture.unattributedDraft())
        session.swapSpeakers()
        XCTAssertFalse(session.draft?.isApprovable ?? true)
        XCTAssertTrue(session.draft?.needsAttributionConfirmation ?? false)
    }
}

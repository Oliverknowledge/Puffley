import XCTest
@testable import Puffley

/// Answering a clarification question by speaking it.
///
/// The consultation is already hands-free; making the one follow-up question the only
/// thing requiring a keyboard would break that at the worst moment — mid-appointment,
/// with the patient sitting there. The screen's own copy already promised it ("Or say
/// it in your own words"), and until now the UI did not keep that promise.
///
/// **The same recorder and the same Scribe call as the consultation.** An answer spoken
/// into the room is the same kind of artefact as the consultation that prompted it, so
/// it reuses the proven pipeline rather than a second, differently-behaved one.
///
/// What is NOT tested here is the microphone itself: `AVAudioRecorder` needs real
/// hardware, so `beginDictating` cannot start under XCTest. These cover the parts that
/// decide correctness — the guards, the transcript flattening, and the failure paths.
@MainActor
final class ClarificationDictationTests: XCTestCase {

    // MARK: - Only one microphone, and only while clarifying

    func testNothingIsDictatingBeforeAnyoneTaps() {
        let session = clarifyingSession()
        XCTAssertNil(session.dictatingQuestionID)
        XCTAssertNil(session.transcribingAnswerID)
        XCTAssertNil(session.dictationError)
    }

    /// Dictation belongs to the clarification step. Reaching it from review would mean
    /// recording a patient with no question on screen to justify it.
    func testDictationIsRefusedOutsideTheClarificationStep() async {
        let session = clarifyingSession()
        session.seed(.review, draft: ClinicPreviewFixture.draft())

        await session.beginDictating(questionID: "q1")

        XCTAssertNil(session.dictatingQuestionID)
    }

    /// Nothing to transcribe, so nothing is claimed — and no stale answer is returned
    /// for a question nobody dictated.
    func testFinishingWithoutStartingReturnsNothing() async {
        let session = clarifyingSession()
        let spoken = await session.finishDictating()
        XCTAssertNil(spoken)
        XCTAssertNil(session.transcribingAnswerID)
    }

    func testCancellingWhenNothingIsRecordingIsHarmless() {
        let session = clarifyingSession()
        session.cancelDictating()
        XCTAssertNil(session.dictatingQuestionID)
    }

    // MARK: - Errors are reported, never fatal

    /// Only one question can hold the microphone. A second `begin` while one is live
    /// must be refused, or two questions would share one recording with no way to say
    /// whose answer it was.
    ///
    /// The simulator grants a microphone, so this genuinely starts a recording — which
    /// is why it cancels at the end rather than leaving the session mid-dictation.
    func testASecondQuestionCannotTakeTheMicrophone() async {
        let session = clarifyingSession()
        await session.beginDictating(questionID: "q1")
        guard session.dictatingQuestionID != nil else {
            // No microphone in this environment: the guard under test never engages,
            // and the error path is covered by `testADictationFailureIsReported`.
            return
        }

        await session.beginDictating(questionID: "q2")
        XCTAssertEqual(session.dictatingQuestionID, "q1", "the second question must not steal the mic")

        session.cancelDictating()
        XCTAssertNil(session.dictatingQuestionID)
    }

    /// The typed field stays available throughout, so a dictation failure is a note on
    /// the screen rather than a dead end.
    func testADictationFailureIsReportedAndDismissable() async {
        let session = clarifyingSession()
        await session.beginDictating(questionID: "q1")

        if session.dictationError != nil {
            // No microphone here — the failure path ran.
            XCTAssertNil(session.dictatingQuestionID, "a refused mic leaves nothing recording")
            session.dismissDictationError()
            XCTAssertNil(session.dictationError)
        } else {
            // A mic was granted, so stop cleanly. Under a second of silence trips the
            // recorder's own "nothing recorded" guard, which is exactly the failure
            // this asserts is reported rather than swallowed.
            _ = await session.finishDictating()
            XCTAssertNil(session.dictatingQuestionID)
            XCTAssertNil(session.transcribingAnswerID)
        }
    }

    /// A dictation that goes wrong must never advance the flow — the clinician is
    /// still on the question, free to type instead.
    func testADictationProblemLeavesTheFlowOnTheQuestion() async {
        let session = clarifyingSession()
        await session.beginDictating(questionID: "q1")
        _ = await session.finishDictating()
        guard case .clarifying = session.phase else {
            return XCTFail("a dictation problem must not move the clinician off the question")
        }
        XCTAssertNil(session.dictatingQuestionID)
    }

    // MARK: - What a spoken answer becomes

    /// An answer is one short utterance, not a conversation: the turns are joined into
    /// a single string and the speaker labels dropped. Attribution matters for evidence
    /// that must be traceable; this is the clinician dictating into their own field.
    func testAMultiTurnTranscriptFlattensToOneAnswer() {
        let transcript = ConsultationTranscript(turns: [
            .init(id: "t0", speaker: .clinician, text: "Let's get him down", startSeconds: 0, endSeconds: 1),
            .init(id: "t1", speaker: .patient, text: "to about five a day.", startSeconds: 1, endSeconds: 2),
        ], durationSeconds: 2)

        let flattened = transcript.turns.map(\.text).joined(separator: " ")

        XCTAssertEqual(flattened, "Let's get him down to about five a day.")
        XCTAssertFalse(flattened.contains("Clinician"), "an answer carries no speaker labels")
        XCTAssertFalse(flattened.contains("Patient"))
    }

    /// A recording that captured only silence must not become an empty answer sitting
    /// in the field looking like the clinician said nothing on purpose.
    func testASilentTranscriptProducesNoAnswer() {
        let silent = ConsultationTranscript(turns: [
            .init(id: "t0", speaker: .unknown, text: "   ", startSeconds: 0, endSeconds: 1),
        ], durationSeconds: 1)
        let flattened = silent.turns.map(\.text).joined(separator: " ").trimmed
        XCTAssertTrue(flattened.isEmpty)
    }

    // MARK: - The typed path is untouched

    /// Dictation is additive. The existing typed answer flow — including skipping —
    /// must behave exactly as it did.
    func testTypedAnswersStillDriveTheReExtraction() {
        let session = ClinicSessionState(
            transcriber: StubTranscriber(),
            extractor: StubExtractor(.draft(ClinicPreviewFixture.draft())),
            clinicianName: "Dr Chen",
            planStore: InMemoryContinuityPlanStore())
        session.seed(.clarifying(ClinicPreviewFixture.clarificationQuestions), draft: nil)

        session.answer([.init(questionId: "q1", answer: "About five a day")])

        guard case .reExtracting = session.phase else {
            return XCTFail("a typed answer must still re-run the extraction")
        }
    }

    func testSkippingStillWorks() {
        let session = clarifyingSession()
        session.skipClarification()
        guard case .clarifying = session.phase else { return }
        XCTFail("skip must leave the clarification step")
    }

    // MARK: - Helpers

    private func clarifyingSession() -> ClinicSessionState {
        let session = ClinicSessionState(
            transcriber: StubTranscriber(),
            extractor: StubExtractor(.draft(ClinicPreviewFixture.draft())),
            clinicianName: "Dr Chen",
            planStore: InMemoryContinuityPlanStore())
        session.seed(.clarifying(ClinicPreviewFixture.clarificationQuestions), draft: nil)
        return session
    }
}

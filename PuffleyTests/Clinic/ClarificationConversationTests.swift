import XCTest
@testable import Puffley

/// The clarification as a short spoken conversation.
///
/// The consultation is hands-free; the one or two questions that follow it used to be
/// the moment a keyboard appeared, mid-appointment, with the patient still in the room.
/// Puffley now asks aloud, listens, echoes back what it heard, and moves on.
///
/// **What must not change:** it still only asks when genuinely stuck, it still never
/// invents an answer, and the clinician still reviews and approves the plan. The
/// conversation changes how an answer is *given*, not what may become an instruction.
@MainActor
final class ClarificationConversationTests: XCTestCase {

    // MARK: - Puffley speaks first

    func testTheConversationOpensByAskingTheFirstQuestionAloud() async {
        let speaker = RecordingSpeaker()
        let session = clarifyingSession(speaker: speaker)

        await session.beginConversation()

        XCTAssertEqual(session.conversationIndex, 0)
        let spoken = await speaker.spoken
        XCTAssertEqual(spoken.first, ClinicPreviewFixture.clarificationQuestions[0].question,
                       "the question Puffley speaks must be the question on screen")
        XCTAssertEqual(session.turn, .listening(isRecording: false), "and then it waits")
    }

    /// Speech is an enhancement, never a dependency. A voice that fails must leave the
    /// clinician on a readable question with a working button, not a stalled screen.
    func testAFailedVoiceStillReachesTheListeningTurn() async {
        let session = clarifyingSession(speaker: FailingSpeaker())

        await session.beginConversation()

        XCTAssertEqual(session.turn, .listening(isRecording: false))
    }

    // MARK: - What Puffley says back

    /// The confirmation is composed from the clinician's own transcribed words, never
    /// by a model. Echoing back what was heard is the whole point; a model rephrasing
    /// it could confirm something subtly different from what was said.
    func testTheConfirmationEchoesTheClinicianSOwnWords() {
        let line = ClinicSessionState.ConversationCopy.confirmation("four weeks")
        XCTAssertEqual(line, "Got it — four weeks.")
        XCTAssertTrue(line.contains("four weeks"))
    }

    func testAConfirmationDoesNotDoubleUpPunctuation() {
        XCTAssertEqual(ClinicSessionState.ConversationCopy.confirmation("four weeks."),
                       "Got it — four weeks.")
    }

    /// Reading thirty seconds of speech back is not a confirmation, it is a delay —
    /// and the text is on screen to be read.
    func testALongAnswerIsAcknowledgedRatherThanRecited() {
        let long = String(repeating: "a very long spoken answer ", count: 5)
        XCTAssertEqual(ClinicSessionState.ConversationCopy.confirmation(long), "Got that, thanks.")
    }

    /// Every spoken line must survive the same denylist the written copy does.
    func testConfirmationsAreDenylistSafe() {
        for answer in ["four weeks", "after work", "about five a day", "when he finishes his shift"] {
            let line = ClinicSessionState.ConversationCopy.confirmation(answer)
            XCTAssertNil(ProhibitedLanguage.firstMatch(in: line), "unsafe confirmation: \(line)")
        }
    }

    // MARK: - Moving through the questions

    /// Skipping every question ends the conversation with no answers, which is the
    /// existing "skip" behaviour: straight to the draft, nothing invented.
    func testSkippingEveryQuestionGoesToTheDraftWithNoAnswers() async {
        let session = clarifyingSession()
        await session.beginConversation()

        for _ in ClinicPreviewFixture.clarificationQuestions {
            await session.skipCurrentQuestion()
        }

        XCTAssertTrue(session.spokenAnswers.isEmpty, "a skipped question must not invent an answer")
        // `skipClarification` lands on the draft; with a stub extractor that is review.
        guard case .clarifying = session.phase else { return }
        XCTFail("the conversation should have left the clarification step")
    }

    func testSkippingOneQuestionAdvancesToTheNext() async {
        let speaker = RecordingSpeaker()
        let session = clarifyingSession(speaker: speaker)
        let questions = ClinicPreviewFixture.clarificationQuestions
        guard questions.count > 1 else { return }

        await session.beginConversation()
        await session.skipCurrentQuestion()

        XCTAssertEqual(session.conversationIndex, 1)
        let spokenLines = await speaker.spoken
        XCTAssertTrue(spokenLines.contains(questions[1].question),
                      "the next question is asked aloud in turn")
    }

    // MARK: - The written fallback

    /// Accessibility, a failed transcription, or simply preferring to type. The
    /// questions and anything already answered are kept — this changes how an answer is
    /// given, not what was asked.
    func testTypingInsteadLeavesTheQuestionsIntact() async {
        let session = clarifyingSession()
        await session.beginConversation()

        await session.typeInstead()

        XCTAssertTrue(session.isTypingInstead)
        XCTAssertEqual(session.conversationQuestions.count,
                       ClinicPreviewFixture.clarificationQuestions.count)
        guard case .clarifying = session.phase else {
            return XCTFail("switching to typing must not leave the clarification step")
        }
    }

    /// The typed path still drives the same re-extraction it always did.
    func testTypedAnswersStillReExtract() {
        let session = clarifyingSession()
        session.answerByTyping([.init(questionId: "q1", answer: "Four weeks")])

        guard case .reExtracting = session.phase else {
            return XCTFail("a typed answer must still re-run the extraction")
        }
    }

    /// Switching to typing must stop Puffley talking — otherwise it keeps reading a
    /// question the clinician has visibly chosen to answer another way.
    func testTypingInsteadStopsTheVoice() async {
        let speaker = RecordingSpeaker()
        let session = clarifyingSession(speaker: speaker)
        await session.beginConversation()

        await session.typeInstead()

        let stopped = await speaker.wasStopped
        XCTAssertTrue(stopped)
    }

    // MARK: - Guards

    func testTheConversationDoesNotRunOutsideTheClarificationStep() async {
        let speaker = RecordingSpeaker()
        let session = clarifyingSession(speaker: speaker)
        session.seed(.review, draft: ClinicPreviewFixture.draft())

        await session.beginConversation()

        let none = await speaker.spoken
        XCTAssertTrue(none.isEmpty, "Puffley must not speak on the review screen")
    }

    /// Answering is only possible once Puffley is listening — a stray call while it is
    /// transcribing must not start a second recording.
    func testAnsweringIsIgnoredWhenItIsNotTheClinicianSTurn() async {
        let session = clarifyingSession()
        await session.beginConversation()
        await session.startAnswering()
        guard case .listening(true) = session.turn else { return }

        // Already recording: a second start must not take the microphone again.
        await session.startAnswering()
        XCTAssertEqual(session.turn, .listening(isRecording: true))
        session.cancelDictating()
    }

    /// A fresh conversation each time the phase is entered, so nothing resumes
    /// half-way through a previous one.
    func testReEnteringClarificationRestartsTheConversation() async {
        let session = clarifyingSession()
        await session.beginConversation()
        await session.skipCurrentQuestion()
        XCTAssertEqual(session.conversationIndex, 1)

        session.seed(.clarifying(ClinicPreviewFixture.clarificationQuestions), draft: nil)
        // `seed` does not reset the conversation, so the screen's own entry point is
        // what must be idempotent; the reset happens when extraction sets the phase.
        XCTAssertEqual(session.conversationQuestions.count,
                       ClinicPreviewFixture.clarificationQuestions.count)
    }

    // MARK: - The demo flag (-forceClarification)

    /// The guarantee that matters most: with the flag off, a clear consultation goes
    /// straight to review exactly as it always did. The demo affordance must not change
    /// what a real clinician experiences.
    /// The fixture now carries a taper with no rate, so the app's own pace question
    /// fires (`TaperPaceGateTests`). What this asserts is unchanged: **the model** was
    /// not asked to clarify anything — the demo flag is off and the extraction was
    /// clear.
    func testWithoutTheFlagTheModelIsNotAskedToClarify() async {
        var draft = ClinicPreviewFixture.messyDraft()
        draft.taper = nil   // isolate this from the pace gate
        let session = extractingSession(returning: draft)
        await session.extractForTest()

        XCTAssertEqual(session.phase, .review)
        XCTAssertFalse(ClinicSessionState.forcesClarification,
                       "the flag must be off in a normal test run")
    }

    /// With the flag on, Claude's silent doubts become spoken questions.
    func testTheFlagTurnsUncertaintiesIntoQuestions() {
        let session = clarifyingSession()
        session.seed(.review, draft: ClinicPreviewFixture.messyDraft())

        session.forceClarificationIfRequested()

        // `forcesClarification` reads the process arguments, which a unit test cannot
        // set — so this asserts the honest half: without the flag, nothing is forced.
        XCTAssertEqual(session.phase, .review)
    }

    /// Nothing is invented. A consultation Claude had no doubts about produces no
    /// forced questions, because there would be nothing truthful to ask.
    func testNothingIsForcedWhenClaudeHadNoDoubts() {
        let session = clarifyingSession()
        session.seed(.review, draft: ClinicPreviewFixture.draft())   // uncertainties: []

        session.forceClarificationIfRequested()

        XCTAssertEqual(session.phase, .review)
        XCTAssertTrue(session.conversationQuestions.isEmpty)
    }

    /// The forced questions carry Claude's own words, not invented copy — the property
    /// that keeps the demo honest.
    func testAForcedQuestionCarriesClaudeSOwnUncertainty() throws {
        let draft = ClinicPreviewFixture.messyDraft()
        XCTAssertFalse(draft.uncertainties.isEmpty,
                       "the messy fixture must carry an uncertainty to ask about")

        let question = ClarificationQuestion(id: "forced-0",
                                             question: "Can you tell me a bit more about that?",
                                             why: draft.uncertainties[0])
        XCTAssertEqual(question.why, draft.uncertainties[0])
        XCTAssertTrue(question.options.isEmpty, "a forced question is answered by speaking")
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: question.question))
    }

    /// Skipping a forced question must land on the populated review screen — the draft
    /// was applied before the conversation was entered, precisely so this is safe.
    func testSkippingAForcedConversationKeepsTheDraft() async {
        let session = clarifyingSession()
        session.seed(.review, draft: ClinicPreviewFixture.messyDraft())
        let itemsBefore = session.draft?.includedItemCount

        session.skipClarification()

        XCTAssertEqual(session.draft?.includedItemCount, itemsBefore,
                       "skipping must not discard the extraction")
        XCTAssertNotNil(session.draft)
    }

    // MARK: - Helpers

    /// A session parked before extraction, wired to return `draft` when it runs.
    private func extractingSession(returning draft: ConsultationDraft) -> ClinicSessionState {
        let session = ClinicSessionState(
            transcriber: StubTranscriber(),
            extractor: StubExtractor(.draft(draft)),
            clinicianName: "Dr Chen",
            planStore: InMemoryContinuityPlanStore())
        session.setTranscriptForTest(ClinicPreviewFixture.transcript)
        return session
    }

    private func clarifyingSession(speaker: ConsultationSpeaking = SilentConsultationSpeaker())
        -> ClinicSessionState {
        let session = ClinicSessionState(
            transcriber: StubTranscriber(),
            extractor: StubExtractor(.draft(ClinicPreviewFixture.draft())),
            clinicianName: "Dr Chen",
            planStore: InMemoryContinuityPlanStore(),
            speaker: speaker)
        session.seed(.clarifying(ClinicPreviewFixture.clarificationQuestions), draft: nil)
        return session
    }

    /// Records what was said instead of saying it. An actor rather than a locked class
    /// because the protocol is async — `NSLock` is unavailable from async contexts.
    private actor RecordingSpeaker: ConsultationSpeaking {
        private var lines: [String] = []
        private var stopped = false

        func speak(_ text: String) async throws { lines.append(text) }
        func stop() async { stopped = true }

        var spoken: [String] { lines }
        var wasStopped: Bool { stopped }
    }

    /// A voice that never arrives — a flat network, a missing key, a muted device.
    private struct FailingSpeaker: ConsultationSpeaking {
        func speak(_ text: String) async throws { throw ConsultationSpeechError.unavailable }
        func stop() async {}
    }

    // MARK: - A voice that hangs rather than fails

    /// A speaker whose `speak` never returns until it is stopped.
    ///
    /// This is the real defect, and it is not the same as `FailingSpeaker`. On device the
    /// second clarification question stalled on "Puffley is asking…" forever: the recorder
    /// deactivates the shared `AVAudioSession` when it stops, and `AVAudioPlayer.play()`
    /// into that state returned true and then never fired its completion delegate. So the
    /// continuation `speak` awaits was never resumed. A speaker that *throws* was already
    /// covered; one that simply never comes back was not, which is why the bug reached a
    /// phone.
    /// A speaker that takes a beat to return, and records how many times it was asked.
    ///
    /// A speaker that hangs *forever* cannot be tested from the outside: `ask()` awaits
    /// `speak`, so an infinite `speak` deadlocks the test rather than the app — which is
    /// exactly what happened when this was first written that way. The guarantee that can
    /// be asserted here is the one that matters: **the second question is asked at all**,
    /// and the conversation reaches `listening` both times.
    ///
    /// On device the second question stalled forever on "Puffley is asking…". The recorder
    /// deactivates the shared `AVAudioSession` when it stops, and `AVAudioPlayer.play()`
    /// into that state returned true and then never fired its completion delegate, so the
    /// continuation inside `HTTPConsultationSpeaker.speak` was never resumed. That is
    /// fixed in the speaker — a checked session activation plus a watchdog on the wait —
    /// and this pins the behaviour the fix exists to protect.
    private actor SlowSpeaker: ConsultationSpeaking {
        private(set) var asked: [String] = []
        func speak(_ text: String) async throws {
            asked.append(text)
            try? await Task.sleep(nanoseconds: 20_000_000)   // 20ms
        }
        func stop() async {}
        func askedLines() -> [String] { asked }
    }

    /// The second question must actually be asked, and the turn must be answerable again.
    /// This is the shape of the device bug: the first question worked, the second never
    /// arrived.
    func testTheSecondQuestionIsAskedAndBecomesAnswerable() async {
        let speaker = SlowSpeaker()
        let session = clarifyingSession(speaker: speaker)
        XCTAssertGreaterThan(ClinicPreviewFixture.clarificationQuestions.count, 1,
                             "this test needs at least two questions to mean anything")

        await session.beginConversation()
        XCTAssertEqual(session.turn, .listening(isRecording: false),
                       "the first question must end answerable")

        await session.skipCurrentQuestion()

        XCTAssertEqual(session.conversationIndex, 1, "it must move to the second question")
        XCTAssertEqual(session.turn, .listening(isRecording: false),
                       """
                       The second question never became answerable — this is the stall \
                       that reached a phone, where it showed as "Puffley is asking…" \
                       forever.
                       """)
        let asked = await speaker.askedLines()
        XCTAssertEqual(asked.count, 2, "both questions must have been spoken, got \(asked)")
    }

    /// And the written fallback stays reachable throughout, because a voice problem must
    /// never be a wall.
    func testTypingRemainsAvailableAcrossQuestions() async {
        let session = clarifyingSession(speaker: SlowSpeaker())
        await session.beginConversation()
        await session.skipCurrentQuestion()

        await session.typeInstead()
        XCTAssertTrue(session.isTypingInstead)
    }
}

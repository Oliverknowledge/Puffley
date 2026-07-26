import XCTest
@testable import Puffley

/// The flow's behaviour under everything that is not the happy path: clarification,
/// failure, offline, and the edits a clinician makes on the way through.
@MainActor
final class ClinicFlowTests: XCTestCase {

    // MARK: - Clarification is minimal, and never a wall

    func testClarificationIsShownWhenTheExtractorGenuinelyNeedsIt() async {
        let state = makeState(.needsClarification(ClinicPreviewFixture.clarificationQuestions))
        await state.runExtractionForTest()
        guard case .clarifying(let questions, _) = state.phase else {
            return XCTFail("expected clarification, got \(state.phase)")
        }
        // Carried through as-is. Asserting a specific count would pin this test to the
        // fixture's size rather than to the behaviour — and the fixture grew to two
        // questions precisely because a one-question fixture could never reach the
        // second-question path where the conversation stalled on a real device.
        XCTAssertEqual(questions, ClinicPreviewFixture.clarificationQuestions)
        XCTAssertFalse(questions.isEmpty)
    }

    /// **Asked once, never twice.** A second round would mean the extraction is
    /// interviewing the clinician; the review screen can express anything a further
    /// question could, and it shows everything at once.
    func testClarificationIsNeverAskedTwice() async {
        let state = makeState(.needsClarification(ClinicPreviewFixture.clarificationQuestions))
        await state.runExtractionForTest()
        state.answer([.init(questionId: "review", answer: "4 weeks")])
        await state.settle()
        XCTAssertEqual(state.phase, .review, "a second ask would be an interview, not a clarification")
    }

    /// Skipping is always available and lands somewhere useful.
    ///
    /// This one caught a real bug: the "asked once" rule originally keyed off
    /// `answers.isEmpty`, and **skipping also produces no answers** — so a clinician
    /// who skipped was shown the identical question again, with no way past it. The
    /// state now tracks whether it has *asked*, not whether it was *answered*.
    func testSkippingClarificationStillReachesADraft() async {
        let state = makeState(.needsClarification(ClinicPreviewFixture.clarificationQuestions))
        await state.runExtractionForTest()
        state.skipClarification()
        await state.settle()
        XCTAssertEqual(state.phase, .review, "skipping must never loop back to the same question")
        XCTAssertNotNil(state.draft, "and must leave something to edit")
    }

    // MARK: - Failure never costs the consultation

    func testAnExtractionFailureOffersAWayForward() async {
        let state = ClinicSessionState(transcriber: StubTranscriber(),
                                       extractor: StubExtractor(.draft(ClinicPreviewFixture.draft()),
                                                                failure: .network),
                                       clinicianName: "Dr Chen")
        await state.runExtractionForTest()
        guard case .failed(let message) = state.phase else {
            return XCTFail("expected a failure, got \(state.phase)")
        }
        XCTAssertEqual(message, ConsultationClientError.network.message)
        XCTAssertFalse(message.isEmpty)
    }

    /// With no draft to go back to, recovery lands on consent — and writing the plan
    /// by hand is always reachable. A clinic with no signal still has to issue plans.
    func testRecoveryFromAFailureWithNoDraftReturnsToConsent() async {
        let state = ClinicSessionState(transcriber: StubTranscriber(),
                                       extractor: StubExtractor(.draft(ClinicPreviewFixture.draft()),
                                                                failure: .timeout),
                                       clinicianName: "Dr Chen")
        await state.runExtractionForTest()
        state.recover()
        XCTAssertEqual(state.phase, .consent)

        state.startBlankDraft()
        XCTAssertEqual(state.phase, .review, "the offline path is always open")
        XCTAssertNotNil(state.draft)
    }

    /// A failure after a draft exists must not throw the draft away.
    func testRecoveryKeepsAnExistingDraft() {
        let state = makeState(.draft(ClinicPreviewFixture.draft()))
        state.seed(.review, draft: ClinicPreviewFixture.draft())
        state.seed(.failed("something went wrong"), draft: nil)
        state.recover()
        XCTAssertEqual(state.phase, .review)
        XCTAssertNotNil(state.draft, "a hitch must not cost the consultation")
    }

    // MARK: - Writing the plan by hand

    /// The blank draft is a real, approvable plan editor — not a degraded one. The
    /// only difference is that nothing was extracted into it.
    func testABlankDraftIsClinicianAuthoredThroughout() {
        let state = ClinicSessionState(transcriber: StubTranscriber(),
                                       extractor: StubExtractor(.draft(ClinicPreviewFixture.draft())),
                                       clinicianName: "Dr Chen")
        state.startBlankDraft()
        guard let draft = state.draft else { return XCTFail("no draft") }
        XCTAssertTrue(draft.goal.isClinicianAuthored)
        XCTAssertTrue(draft.transcript.turns.isEmpty)
        XCTAssertTrue(state.droppedItems.isEmpty, "nothing was extracted, so nothing was dropped")
    }

    func testAHandWrittenPlanReachesTheSameApproval() throws {
        let state = ClinicSessionState(transcriber: StubTranscriber(),
                                       extractor: StubExtractor(.draft(ClinicPreviewFixture.draft())),
                                       clinicianName: "Dr Chen")
        state.startBlankDraft()
        state.update { $0.goal = $0.goal.edited(to: "Cut down to ten a day") }
        state.presentToPatient()
        state.patientConfirms()
        state.clinicianApproves()

        guard case .handoff(let plan, _) = state.phase else {
            return XCTFail("a hand-written plan must reach approval too")
        }
        XCTAssertEqual(plan.goal.text, "Cut down to ten a day")
        XCTAssertTrue(plan.prohibits(.medication), "and carries the same boundary")
    }

    // MARK: - Editing

    func testEditingAnItemMarksItAsTheClinicianWording() {
        let state = makeState(.draft(ClinicPreviewFixture.draft()))
        state.seed(.review, draft: ClinicPreviewFixture.draft())
        XCTAssertFalse(state.draft?.goal.isEdited ?? true)

        state.update { $0.goal = $0.goal.edited(to: "Five a day or fewer") }
        XCTAssertTrue(state.draft?.goal.isEdited ?? false)
        XCTAssertEqual(state.draft?.goal.authorship, .clinicianEdited)
        XCTAssertEqual(state.draft?.editedItemCount, 1)
    }

    /// Whitespace is not an edit — otherwise the review screen would report changes
    /// the clinician did not make.
    func testTrailingWhitespaceIsNotAnEdit() {
        var item = ClinicPreviewFixture.draft().goal
        item = item.edited(to: item.text + "  ")
        XCTAssertFalse(item.isEdited)
    }

    /// A removed item is excluded but remembered, so "the AI proposed this and I
    /// declined it" survives to the approval screen.
    func testARemovedItemIsExcludedButRemembered() {
        let state = makeState(.draft(ClinicPreviewFixture.draft()))
        state.seed(.review, draft: ClinicPreviewFixture.draft())
        state.update { $0.triggers[0] = $0.triggers[0].removed() }

        XCTAssertFalse(state.draft?.triggers[0].isIncluded ?? true)
        XCTAssertEqual(state.draft?.removedItems.count, 1)
        XCTAssertEqual(state.draft?.removedItems.first?.extractedText,
                       "Just after finishing work, before dinner")
    }

    func testAnEmptyItemDoesNotCountAsIncluded() {
        var item = ConsultationDraft.DraftItem(text: "something", isClinicianAuthored: true)
        item = item.edited(to: "   ")
        XCTAssertFalse(item.isIncluded, "an item nobody finished typing is not in the plan")
    }

    // MARK: - Cancelling

    /// A clinician who cancels has decided this should not have been recorded, so
    /// everything goes.
    func testCancellingDiscardsTheWholeConsultation() {
        let state = makeState(.draft(ClinicPreviewFixture.draft()))
        state.seed(.review, draft: ClinicPreviewFixture.draft())
        state.cancel()

        XCTAssertEqual(state.phase, .consent)
        XCTAssertNil(state.draft)
        XCTAssertNil(state.transcript)
        XCTAssertFalse(state.patientVerified)
    }

    // MARK: - Transcript reading

    func testContextAroundACitationIncludesBothSidesOfTheExchange() {
        let context = ClinicPreviewFixture.transcript.context(around: "turn_6")
        XCTAssertEqual(context.map(\.id), ["turn_5", "turn_6", "turn_7"],
                       "a quote is checkable only when you can see what prompted it")
    }

    func testContextAtTheEdgesOfTheTranscriptDoesNotOverrun() {
        XCTAssertEqual(ClinicPreviewFixture.transcript.context(around: "turn_0").map(\.id),
                       ["turn_0", "turn_1"])
        XCTAssertEqual(ClinicPreviewFixture.transcript.context(around: "turn_10").map(\.id),
                       ["turn_9", "turn_10"])
    }

    func testAnUnknownTurnYieldsNoContextRatherThanTheWrongContext() {
        XCTAssertTrue(ClinicPreviewFixture.transcript.context(around: "turn_99").isEmpty)
    }

    func testTimecodesReadAsMinutesAndSeconds() {
        XCTAssertEqual(ConsultationTranscript.timecode(0), "00:00")
        XCTAssertEqual(ConsultationTranscript.timecode(258), "04:18")
        XCTAssertEqual(ConsultationTranscript.timecode(-5), "00:00", "never a negative time")
    }

    /// The attributed form is what the extractor reads, so it has to carry who spoke.
    /// An extractor that cannot tell the two apart cannot honestly attribute anything.
    func testTheAttributedTranscriptNamesEverySpeaker() {
        let text = ClinicPreviewFixture.transcript.attributedText
        XCTAssertTrue(text.contains("Clinician:"))
        XCTAssertTrue(text.contains("Patient:"))
        // turn_1 starts at 5.52s, which rounds to 00:06.
        XCTAssertTrue(text.contains("[00:06]"), "and when they said it")
    }

    // MARK: - Helpers

    private func makeState(_ outcome: ExtractionOutcome) -> ClinicSessionState {
        ClinicSessionState(transcriber: StubTranscriber(),
                           extractor: StubExtractor(outcome),
                           clinicianName: "Dr Amara Chen")
    }
}

private extension ClinicSessionState {
    /// Drive extraction directly, with a transcript already in place. The real entry
    /// point starts at the microphone, which a unit test has no business touching.
    func runExtractionForTest() async {
        seed(.extracting, draft: nil)
        setTranscriptForTest(ClinicPreviewFixture.transcript)
        await extractForTest()
    }

    /// Let the `Task` the state machine spawned finish before asserting.
    ///
    /// Polls rather than yielding a fixed number of times: the extraction Task is
    /// started by `answer`/`skipClarification` and a bare `Task.yield()` returns
    /// before it has run, which made this pass or fail on timing.
    func settle() async {
        for _ in 0..<200 {
            if phase != .reExtracting { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}

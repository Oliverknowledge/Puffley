import XCTest
import SwiftUI
@testable import Puffley

/// The one question the app asks for itself.
///
/// How fast to step down is a closed choice over three values that a consultation
/// rarely states out loud. Asking the *model* to remember to ask for it — when the same
/// prompt tells it the strong default is no questions — would make the one field the
/// plan cannot do without into the least reliable one. So the draft comes back, and if
/// it carries numbers but no rate, the app asks.
///
/// The properties that matter: it fires exactly when it should, it never re-extracts a
/// settled consultation, and an answer it cannot understand leaves the rate unset
/// rather than guessing at a clinical decision.
@MainActor
final class TaperPaceGateTests: XCTestCase {

    // MARK: - When it fires

    func testTheGateFiresWhenATaperHasNoRate() async {
        let session = await extracted(draft: draft(taper: taperWithoutRate()))

        guard case .clarifying(let questions, let origin) = session.phase else {
            return XCTFail("a taper with no rate must be asked about, got \(session.phase)")
        }
        XCTAssertEqual(origin, .taperPace)
        XCTAssertEqual(questions.count, 1, "one question — the rate, and nothing else")
        XCTAssertEqual(questions.first?.id, ClinicSessionState.paceQuestionID)
        XCTAssertEqual(questions.first?.options.count, TaperPace.allCases.count)
    }

    /// A consultation with no numbers has no curve to set a rate for. Asking anyway
    /// would be a question with no purpose, which is the thing the Minimum Question
    /// Policy exists to prevent.
    func testTheGateDoesNotFireWithoutATaper() async {
        let session = await extracted(draft: draft(taper: nil))
        XCTAssertEqual(session.phase, .review)
    }

    /// A clinician who stated the rate has already answered.
    func testTheGateDoesNotFireWhenTheRateIsAlreadySet() async {
        let session = await extracted(draft: draft(taper: taperWithRate(10)))
        XCTAssertEqual(session.phase, .review)
    }

    // MARK: - Answering

    func testATappedOptionSetsTheRate() async {
        let session = await extracted(draft: draft(taper: taperWithoutRate()))
        await answer(session, ClinicSessionState.PaceCopy.option(.faster))

        XCTAssertEqual(session.phase, .review)
        XCTAssertEqual(session.draft?.taper?.weeklyReductionPercent, 15)
    }

    func testEachPaceMapsToItsOwnRate() async {
        for (pace, expected) in [(TaperPace.gentle, 5), (.steady, 10), (.faster, 15)] {
            let session = await extracted(draft: draft(taper: taperWithoutRate()))
            await answer(session, ClinicSessionState.PaceCopy.option(pace))
            XCTAssertEqual(session.draft?.taper?.weeklyReductionPercent, expected,
                           "\(pace.displayName) should be \(expected)%")
        }
    }

    /// A spoken answer is matched on the pace name, so a natural sentence works without
    /// the clinician having to read the option back verbatim.
    func testASpokenAnswerIsMatchedOnTheName() async {
        let session = await extracted(draft: draft(taper: taperWithoutRate()))
        await answer(session, "let's go steady with him I think")
        XCTAssertEqual(session.draft?.taper?.weeklyReductionPercent, 10)
    }

    /// **A typed answer is deliberate.** If a clinician writes something the app cannot
    /// read, taking them at their word and moving on is right — the review screen shows
    /// the rate as "Not set" and they can pick it there.
    func testAnUnrecognisedTypedAnswerLeavesTheRateUnset() async {
        let session = await extracted(draft: draft(taper: taperWithoutRate()))
        await answer(session, "mm, whatever you think is best")

        XCTAssertEqual(session.phase, .review, "the flow still moves on")
        XCTAssertNil(session.draft?.taper?.weeklyReductionPercent)
        XCTAssertNotNil(session.draft?.taper, "the rest of the taper survives")
    }

    /// **A mishearing is not an answer.** A failed transcription means the question was
    /// asked, the clinician answered, and the app did not hear it. Defaulting there
    /// would silently choose a taper nobody picked — so speech gets one retry.
    func testAnUnheardSpokenAnswerAsksAgainRatherThanDefaulting() async {
        let session = await extracted(draft: draft(taper: taperWithoutRate()))
        await speak(session, "mm, whatever you think is best")

        guard case .clarifying(let questions, let origin) = session.phase else {
            return XCTFail("a mishearing must ask again, got \(session.phase)")
        }
        XCTAssertEqual(origin, .taperPace)
        XCTAssertEqual(questions.first?.question, ClinicSessionState.PaceCopy.retryQuestion)
        XCTAssertNil(session.draft?.taper?.weeklyReductionPercent, "nothing was chosen yet")
    }

    /// The retry is answerable, and the second attempt lands normally.
    func testTheRetryAcceptsAGoodAnswer() async {
        let session = await extracted(draft: draft(taper: taperWithoutRate()))
        await speak(session, "sorry what")
        await speak(session, "steady")

        XCTAssertEqual(session.phase, .review)
        XCTAssertEqual(session.draft?.taper?.weeklyReductionPercent, 10)
    }

    /// One retry, not an interrogation. A second miss falls back to the default, and the
    /// review screen shows the rate as "Not set" so nothing is hidden.
    func testASecondMishearingFallsBackRatherThanAskingForever() async {
        let session = await extracted(draft: draft(taper: taperWithoutRate()))
        await speak(session, "sorry what")
        await speak(session, "still nonsense")

        XCTAssertEqual(session.phase, .review, "two misses is enough — this is not an interrogation")
        XCTAssertNil(session.draft?.taper?.weeklyReductionPercent)
    }

    /// Puffley owns the failure. "I didn't catch that" — never "you were unclear".
    func testTheRetryBlamesPuffleyAndNarrowsTheChoice() {
        let retry = ClinicSessionState.PaceCopy.retryQuestion
        XCTAssertTrue(retry.contains("I didn't catch that"))
        for pace in TaperPace.allCases {
            XCTAssertTrue(retry.lowercased().contains(pace.displayName.lowercased()),
                          "the retry should name \(pace.displayName) so the answer is easy")
        }
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: retry))
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: ClinicSessionState.PaceCopy.retryWhy))
    }

    func testAnsweringNeverReExtracts() async {
        let extractor = CountingExtractor(.draft(draft(taper: taperWithoutRate())))
        let session = makeSession(extractor: extractor)
        await session.extractForTest()
        XCTAssertEqual(extractor.calls, 1)

        await answer(session, ClinicSessionState.PaceCopy.option(.steady))

        XCTAssertEqual(extractor.calls, 1,
                       "the draft is already settled — re-extracting would let the model "
                       + "reconsider a consultation the clinician has finished with")
    }

    // MARK: - Skipping

    /// A question must never be a wall. Skipping returns to a populated review screen,
    /// which is why the draft is applied *before* the question is asked.
    func testSkippingKeepsTheDraftAndReturnsToReview() async {
        let session = await extracted(draft: draft(taper: taperWithoutRate()))
        session.skipClarification()

        XCTAssertEqual(session.phase, .review)
        XCTAssertNotNil(session.draft, "the extraction is not discarded")
        XCTAssertNil(session.draft?.taper?.weeklyReductionPercent)
    }

    /// The pace question is the app's own. It must not consume the single round the
    /// extractor is allowed, or a genuine model question later would be swallowed.
    func testThePaceQuestionDoesNotSpendTheModelsClarificationRound() async {
        let session = await extracted(draft: draft(taper: taperWithoutRate()))
        session.skipClarification()

        // If the pace gate had set `hasAskedForClarification`, a model question arriving
        // now would be dropped straight to review instead of being asked.
        session.seed(.extracting, draft: nil)
        let questions = ClinicPreviewFixture.clarificationQuestions
        session.seed(.clarifying(questions), draft: nil)
        XCTAssertEqual(session.conversationQuestions.count, questions.count)
    }

    // MARK: - Copy

    func testTheQuestionNamesThePatientAndTheOptionsCarryTheirRates() {
        XCTAssertEqual(ClinicSessionState.PaceCopy.question(patient: "Sam"),
                       "How quickly should Sam cut down each week?")
        XCTAssertEqual(ClinicSessionState.PaceCopy.question(patient: "  "),
                       "How quickly should they cut down each week?",
                       "a missing name must not leave a pronoun-shaped hole")
        XCTAssertEqual(ClinicSessionState.PaceCopy.option(.steady), "Steady — 10% a week")
    }

    func testEverySpokenLineIsDenylistSafe() {
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: ClinicSessionState.PaceCopy.question(patient: "Sam")))
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: ClinicSessionState.PaceCopy.why(clinician: "Dr Chen")))
        for pace in TaperPace.allCases {
            XCTAssertNil(ProhibitedLanguage.firstMatch(in: ClinicSessionState.PaceCopy.option(pace)))
        }
    }

    // MARK: - The review screen

    /// The taper section renders, and renders the numbers with their quotes. A section
    /// that silently failed to lay out would mean the clinician approves numbers they
    /// were never shown.
    func testTheReviewScreenRendersWithATaper() {
        let session = ClinicSessionState(clinicianName: "Dr Chen",
                                         planStore: InMemoryContinuityPlanStore())
        session.seed(.review, draft: draft(taper: taperWithRate(10)))
        XCTAssertNotNil(ImageRenderer(content: DraftReviewView(state: session).frame(width: 390)).uiImage)
    }

    func testTheReviewScreenRendersWithoutATaper() {
        let session = ClinicSessionState(clinicianName: "Dr Chen",
                                         planStore: InMemoryContinuityPlanStore())
        session.seed(.review, draft: draft(taper: nil))
        XCTAssertNotNil(ImageRenderer(content: DraftReviewView(state: session).frame(width: 390)).uiImage)
    }

    /// The rate reads as unset rather than as a number, so a clinician who skipped the
    /// question is never shown a rate they did not choose.
    func testAnUnsetRateReadsAsNotSet() {
        XCTAssertEqual(DraftReviewView.Copy.rateValue(nil), "Not set")
        XCTAssertEqual(DraftReviewView.Copy.rateValue(10), "10% a week")
    }

    func testTheTaperIntroNamesThePatient() {
        XCTAssertTrue(DraftReviewView.Copy.taperIntro(patient: "Sam").contains("Sam confirms"))
        XCTAssertTrue(DraftReviewView.Copy.taperIntro(patient: " ").contains("They confirm"))
    }

    // MARK: - Helpers

    private func taperWithoutRate() -> ContinuityPlan.Taper {
        .init(currentPerDay: .init(value: 15, source: "I am on about 15 at the moment"),
              targetPerDay: .init(value: 5, source: "get down to under five a day"))
    }

    private func taperWithRate(_ percent: Int) -> ContinuityPlan.Taper {
        .init(currentPerDay: .init(value: 15, source: "I am on about 15 at the moment"),
              weeklyReductionPercent: percent)
    }

    private func draft(taper: ContinuityPlan.Taper?) -> ConsultationDraft {
        var draft = ClinicPreviewFixture.draft()
        draft.taper = taper
        return draft
    }

    private func makeSession(extractor: ConsultationExtracting) -> ClinicSessionState {
        let session = ClinicSessionState(transcriber: StubTranscriber(),
                                         extractor: extractor,
                                         clinicianName: "Dr Chen",
                                         planStore: InMemoryContinuityPlanStore())
        session.patientFirstName = "Sam"
        session.setTranscriptForTest(ClinicPreviewFixture.transcript)
        return session
    }

    /// A session that has run a real extraction and landed wherever that leaves it.
    private func extracted(draft: ConsultationDraft) async -> ClinicSessionState {
        let session = makeSession(extractor: StubExtractor(.draft(draft)))
        await session.extractForTest()
        return session
    }

    /// The typed/tapped path — what `ClarificationView` calls on submit.
    private func answer(_ session: ClinicSessionState, _ text: String) async {
        session.answer([.init(questionId: ClinicSessionState.paceQuestionID, answer: text)])
    }

    /// The spoken path — what the conversation calls when Scribe returns. This is the
    /// one that earns a retry, so the two must be driven differently.
    private func speak(_ session: ClinicSessionState, _ text: String) async {
        session.recordSpokenAnswerForTest(text)
        await session.finishConversationForTest()
    }

    /// Counts extraction calls, to prove a pace answer does not trigger a second one.
    private final class CountingExtractor: ConsultationExtracting, @unchecked Sendable {
        private let outcome: ExtractionOutcome
        private(set) var calls = 0

        init(_ outcome: ExtractionOutcome) { self.outcome = outcome }

        func extract(transcript: ConsultationTranscript, patientFirstName: String,
                     answers: [ClarificationAnswer]) async throws -> ExtractionOutcome {
            calls += 1
            return outcome
        }
    }
}

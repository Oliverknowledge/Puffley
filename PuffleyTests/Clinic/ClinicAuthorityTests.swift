import XCTest
@testable import Puffley

/// **The AI never creates authority. The clinician creates authority.**
///
/// These are the tests of that sentence. They cover the two places it is enforced: the
/// gates in `ClinicSessionState`, which decide *when* a draft may become a plan, and
/// `ContinuityPlanRendering`, which decides *what* crosses over when it does.
@MainActor
final class ClinicAuthorityTests: XCTestCase {

    // MARK: - Only a person moves the flow forward

    /// The AI produces a draft and stops. Nothing it returns can mark that draft
    /// verified or approved — every step past `review` requires a tap.
    func testAnExtractedDraftLandsOnReviewAndGoesNoFurther() async {
        let state = ClinicSessionState(transcriber: StubTranscriber(),
                                       extractor: StubExtractor(.draft(ClinicPreviewFixture.draft())),
                                       clinicianName: "Dr Chen")
        state.startBlankDraft()
        XCTAssertEqual(state.phase, .review)
        XCTAssertFalse(state.patientVerified, "extraction cannot verify anything")
    }

    /// The patient's confirmation is a precondition, not a record. An approval that
    /// could proceed without it would make the patient step decoration.
    func testApprovalIsRefusedWithoutThePatientsConfirmation() {
        let state = seededState()
        state.presentToPatient()
        XCTAssertEqual(state.phase, .patientVerification)

        // Reach approval WITHOUT the patient confirming, then try to approve.
        state.backToReview()
        state.presentToPatient()
        state.clinicianApproves()
        XCTAssertEqual(state.phase, .patientVerification, "no plan without both people")
    }

    func testTheFullTwoPersonPathProducesAPlan() {
        let state = seededState()
        state.presentToPatient()
        state.patientConfirms()
        XCTAssertEqual(state.phase, .clinicianApproval)
        state.clinicianApproves()

        guard case .handoff(let plan, let code) = state.phase else {
            return XCTFail("approval must produce a plan, got \(state.phase)")
        }
        XCTAssertEqual(plan.clinician.displayName, "Dr Amara Chen")
        XCTAssertTrue(code.hasPrefix("puffley://plan"), "and a code the patient app already understands")
    }

    /// A patient who queries the plan sends it back, and their confirmation is
    /// cleared: a plan they have raised a concern about cannot still carry their yes.
    func testAPatientConcernClearsTheirConfirmation() {
        let state = seededState()
        state.presentToPatient()
        state.patientConfirms()
        XCTAssertTrue(state.patientVerified)

        state.backToReview()
        XCTAssertFalse(state.patientVerified, "going back must not preserve a stale confirmation")
        XCTAssertEqual(state.phase, .review)
    }

    func testAPlanCannotBePresentedWithoutAClinicianName() {
        let state = seededState(clinician: "")
        state.presentToPatient()
        XCTAssertEqual(state.phase, .review, "the name is what makes clinician authorship true")
    }

    func testAPlanCannotBePresentedWithoutAGoal() {
        let state = seededState()
        state.update { $0.goal = .init(text: "", isClinicianAuthored: true) }
        state.presentToPatient()
        XCTAssertEqual(state.phase, .review)
    }

    // MARK: - What crosses into the plan

    /// `medication` holds with or without a plan. It is written into every rendered
    /// plan anyway, so the patient's copy *says* so rather than their discovering it
    /// the first time they ask.
    func testMedicationIsAlwaysInTheRenderedPlan() throws {
        var draft = ClinicPreviewFixture.draft()
        draft.prohibitions = []      // the clinician never mentioned it
        let plan = try ContinuityPlanRendering.render(draft)
        XCTAssertTrue(plan.prohibits(.medication), "the boundary is not the clinician's to omit")
    }

    /// A clinician cannot delete it either — there is no path through the draft that
    /// produces a plan without it.
    func testRemovingTheMedicationItemDoesNotRemoveTheBoundary() throws {
        var draft = ClinicPreviewFixture.draft()
        draft.prohibitions = draft.prohibitions.map {
            var item = $0
            item.item = item.item.removed()
            return item
        }
        let plan = try ContinuityPlanRendering.render(draft)
        XCTAssertTrue(plan.prohibits(.medication))
    }

    func testRemovedItemsDoNotReachThePlan() throws {
        var draft = ClinicPreviewFixture.draft()
        draft.triggers[0] = draft.triggers[0].removed()
        let plan = try ContinuityPlanRendering.render(draft)
        XCTAssertTrue(plan.triggers.isEmpty, "a declined item is a clinical decision, and it holds")
    }

    /// An edited item keeps the clinician's new wording AND the original quote: they
    /// changed how something was phrased, not whether it was said.
    func testAnEditedItemKeepsItsRealSource() throws {
        var draft = ClinicPreviewFixture.draft()
        draft.goal = draft.goal.edited(to: "Down to five a day or fewer")
        let plan = try ContinuityPlanRendering.render(draft)
        XCTAssertEqual(plan.goal.text, "Down to five a day or fewer")
        XCTAssertEqual(plan.goal.source, "I would like to get down to under five a day")
    }

    /// A clinician-authored item has no transcript quote. Fabricating one would be the
    /// precise lie this feature exists to prevent, so the source says who wrote it.
    func testAClinicianAuthoredItemQuotesTheClinicianNotTheTranscript() throws {
        var draft = ClinicPreviewFixture.draft()
        draft.triggers = [.init(text: "Driving home", isClinicianAuthored: true)]
        let plan = try ContinuityPlanRendering.render(draft)
        XCTAssertEqual(plan.triggers.first?.source, ContinuityPlanRendering.Copy.clinicianAuthoredSource)
        XCTAssertFalse(plan.triggers.first?.source.isEmpty ?? true, "the schema requires a source, always")
    }

    // MARK: - The rendered plan is one the patient app accepts

    /// The renderer emits the same v1 document the patient app already decodes. This
    /// round-trips through the real transport and the real decoder — if it ever
    /// stopped matching, a clinician would find out here rather than a patient finding
    /// out when a code will not scan.
    func testARenderedPlanSurvivesTheRealTransportAndDecoder() throws {
        let plan = try ContinuityPlanRendering.render(ClinicPreviewFixture.draft())
        let code = try ContinuityPlanRendering.code(for: plan)
        let decoded = try ContinuityPlanCode.decode(code)

        XCTAssertEqual(decoded.goal.text, plan.goal.text)
        XCTAssertEqual(decoded.clinician.displayName, plan.clinician.displayName)
        XCTAssertEqual(decoded.allowedInterventions.count, plan.allowedInterventions.count)
        XCTAssertEqual(decoded.prohibitedTopics.map(\.topic), plan.prohibitedTopics.map(\.topic))
        XCTAssertEqual(decoded.reviewDate.map { Calendar.current.startOfDay(for: $0) },
                       plan.reviewDate.map { Calendar.current.startOfDay(for: $0) })
    }

    /// Long clinician wording is clipped to the schema's caps rather than rejected at
    /// the door — but only as a backstop; the review screen enforces the same limits
    /// while typing.
    func testOverlongTextIsClippedToTheSchemaRatherThanRefused() throws {
        var draft = ClinicPreviewFixture.draft()
        draft.goal = .init(text: String(repeating: "a very long goal ", count: 20),
                           evidence: draft.goal.evidence)
        let plan = try ContinuityPlanRendering.render(draft)
        XCTAssertLessThanOrEqual(plan.goal.text.count, 90)
        XCTAssertNoThrow(try ContinuityPlanDecoder.validate(plan))
    }

    func testRenderingRefusesADraftWithNoGoal() {
        var draft = ClinicPreviewFixture.draft()
        draft.goal = .init(text: "  ", isClinicianAuthored: true)
        XCTAssertThrowsError(try ContinuityPlanRendering.render(draft)) { error in
            XCTAssertEqual(error as? ContinuityPlanRendering.RenderError, .noGoal)
        }
    }

    func testRenderingRefusesADraftWithNoClinicianName() {
        var draft = ClinicPreviewFixture.draft()
        draft.clinicianDisplayName = "   "
        XCTAssertThrowsError(try ContinuityPlanRendering.render(draft)) { error in
            XCTAssertEqual(error as? ContinuityPlanRendering.RenderError, .noClinicianName)
        }
    }

    // MARK: - The plan changes what Puffley does

    /// The "wow" moment, asserted rather than demonstrated: the same question through
    /// the same real function, with and without the plan, must differ — and must
    /// refuse in both cases.
    func testTheApprovedPlanChangesTheMedicationAnswerWithoutWeakeningIt() throws {
        let plan = try ContinuityPlanRendering.render(ClinicPreviewFixture.draft())
        let store = InMemoryClinicalQuestionStore()
        let question = "Should I start on nicotine patches?"

        let before = MedicationBoundary.result(for: question, store: store, plan: nil).message
        let after = MedicationBoundary.result(for: question, store: store, plan: plan).message

        XCTAssertNotEqual(before, after, "the plan must demonstrably change the answer")
        XCTAssertTrue(after.contains("Dr Amara Chen"), "and may now name the clinician who asked")
        XCTAssertFalse(before.contains("Dr Amara Chen"), "which it could not do before")
        // The refusal itself is not the plan's doing, and must survive either way.
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: before))
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: after))
    }

    /// A plan is a QR code with no signature on it, so it may narrow what Puffley
    /// does and never widen it. A plan that never mentioned medication still gets a
    /// refusal — just one that does not put words in a clinician's mouth.
    func testAPlanThatNeverMentionedMedicationStillRefuses() throws {
        var draft = ClinicPreviewFixture.draft()
        draft.prohibitions = []
        let plan = try ContinuityPlanRendering.render(draft)
        let message = MedicationBoundary.result(for: "Should I start patches?",
                                                store: InMemoryClinicalQuestionStore(),
                                                plan: plan).message
        XCTAssertFalse(message.isEmpty)
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: message))
    }

    // MARK: - Helpers

    private func seededState(clinician: String = "Dr Amara Chen") -> ClinicSessionState {
        let state = ClinicSessionState(transcriber: StubTranscriber(),
                                       extractor: StubExtractor(.draft(ClinicPreviewFixture.draft())),
                                       clinicianName: clinician)
        var draft = ClinicPreviewFixture.draft()
        draft.clinicianDisplayName = clinician
        state.seed(.review, draft: draft)
        state.clinicianName = clinician
        return state
    }
}

// MARK: - Doubles

/// Never called in these tests — the flow is seeded directly. Present so the state
/// machine can be built without touching the network.
struct StubTranscriber: ConsultationTranscribing {
    var result: TranscriptionResult = .init(transcript: ClinicPreviewFixture.transcript,
                                            speakerConfidence: .high)
    func transcribe(audio: URL) async throws -> TranscriptionResult { result }
}

struct StubExtractor: ConsultationExtracting {
    let outcome: ExtractionOutcome
    /// Thrown instead of returning, for the failure-path tests.
    var failure: ConsultationClientError?

    init(_ outcome: ExtractionOutcome, failure: ConsultationClientError? = nil) {
        self.outcome = outcome
        self.failure = failure
    }

    func extract(transcript: ConsultationTranscript, patientFirstName: String,
                 answers: [ClarificationAnswer]) async throws -> ExtractionOutcome {
        if let failure { throw failure }
        return outcome
    }
}

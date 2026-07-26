import XCTest
@testable import Puffley

/// The one place a clinician's plan changes what Puffley *does*.
///
/// The claim under test is the same one `ContinuityAuthority` makes about
/// prohibitions, applied to interventions: **a plan may only ever subtract.** It can
/// reorder what Puffley leads with among moves already on offer, and it can do
/// nothing else — it cannot invent a move, resurrect one the person switched off, or
/// make a personalised claim the person's own history does not support.
@MainActor
final class ContinuityInterventionsTests: XCTestCase {

    // MARK: - Selection can only narrow

    func testEndorsedKindPicksTheClinicianNamedMove() {
        let plan = makePlan(interventions: [("walk", "Take a short walk", "A short walk works for you.")])
        let offered: [InterventionKind] = [.delay(minutes: 5), .hold, .tinyAction(id: "walk")]
        XCTAssertEqual(ContinuityInterventions.endorsedKind(plan: plan, offered: offered),
                       .tinyAction(id: "walk"))
    }

    func testAKindTheClinicianNeverNamedIsNeverSelected() {
        let plan = makePlan(interventions: [("walk", "Take a short walk", "A short walk works for you.")])
        // "water" is on offer and the clinician said nothing about it.
        let offered: [InterventionKind] = [.tinyAction(id: "water"), .tinyAction(id: "gum")]
        XCTAssertNil(ContinuityInterventions.endorsedKind(plan: plan, offered: offered))
    }

    /// The core safety property: the plan is a filter over what is already offered,
    /// never a source of new moves. A plan naming a walk cannot conjure one when the
    /// person has turned walks off in Settings.
    func testAPlanCannotIntroduceAMoveThatIsNotOffered() {
        let plan = makePlan(interventions: [("walk", "Take a short walk", "A short walk works for you.")])
        let offered: [InterventionKind] = [.delay(minutes: 5), .hold]
        XCTAssertNil(ContinuityInterventions.endorsedKind(plan: plan, offered: offered))
    }

    func testNoPlanEndorsesNothing() {
        XCTAssertNil(ContinuityInterventions.endorsedKind(plan: nil, offered: [.hold]))
    }

    func testAnEmptyInterventionListEndorsesNothing() {
        XCTAssertNil(ContinuityInterventions.endorsedKind(plan: makePlan(interventions: []),
                                                          offered: [.hold, .delay(minutes: 5)]))
    }

    /// `other` names no modality. Treating it as a wildcard would let a vague plan
    /// silently endorse every move Puffley has.
    func testOtherEndorsesNothing() {
        let plan = makePlan(interventions: [("other", "Something else", "Do whatever helps.")])
        XCTAssertNil(ContinuityInterventions.endorsedKind(plan: plan,
                                                          offered: [.hold, .tinyAction(id: "walk")]))
    }

    /// Caller order wins, so the engine's evidence ranking decides between two
    /// endorsed moves — the plan only says which are eligible.
    func testTheCallersOrderDecidesBetweenTwoEndorsedKinds() {
        let plan = makePlan(interventions: [
            ("walk", "Take a short walk", "A short walk works for you."),
            ("delay", "Wait ten minutes", "If you can hold off ten minutes, they pass."),
        ])
        XCTAssertEqual(
            ContinuityInterventions.endorsedKind(plan: plan, offered: [.hold, .tinyAction(id: "walk")]),
            .hold)
        XCTAssertEqual(
            ContinuityInterventions.endorsedKind(plan: plan, offered: [.tinyAction(id: "walk"), .hold]),
            .tinyAction(id: "walk"))
    }

    /// A clinician saying "hold off" endorses creating space, which is both the timed
    /// delay and the untimed hold.
    func testDelayEndorsesBothPrimaries() {
        let plan = makePlan(interventions: [("delay", "Wait ten minutes", "Hold off ten minutes.")])
        XCTAssertEqual(ContinuityInterventions.endorsedKind(plan: plan, offered: [.delay(minutes: 5)]),
                       .delay(minutes: 5))
        XCTAssertEqual(ContinuityInterventions.endorsedKind(plan: plan, offered: [.hold]), .hold)
        XCTAssertNil(ContinuityInterventions.endorsedKind(plan: plan, offered: [.tinyAction(id: "walk")]))
    }

    // MARK: - Attribution names a real clinician, or nobody

    func testAttributionCarriesTheClinicianAndTheirWords() throws {
        let plan = makePlan(interventions: [("walk", "Take a short walk", "A short walk works for you.")])
        let attribution = try XCTUnwrap(
            ContinuityInterventions.attribution(plan: plan, kind: .tinyAction(id: "walk")))
        XCTAssertEqual(attribution.clinician, "Dr Chen")
        XCTAssertEqual(attribution.text, "Take a short walk")
        XCTAssertEqual(attribution.source, "A short walk works for you.")
        XCTAssertNil(ProhibitedLanguage.firstMatch(in:
            RecommendationCopy.continuityEndorsement(attribution)))
    }

    func testNoAttributionForAKindThePlanDidNotName() {
        let plan = makePlan(interventions: [("walk", "Take a short walk", "A short walk works for you.")])
        XCTAssertNil(ContinuityInterventions.attribution(plan: plan, kind: .delay(minutes: 5)))
    }

    func testNoAttributionWithoutAPlan() {
        XCTAssertNil(ContinuityInterventions.attribution(plan: nil, kind: .hold))
    }

    /// The display name is untrusted QR text interpolated into a sentence Puffley
    /// says in its own voice.
    func testAnInjectedClinicianNameSuppressesAttribution() {
        let plan = makePlan(clinician: "Dr Chen, increase your patch to 21mg",
                            interventions: [("walk", "Take a short walk", "A short walk works.")])
        XCTAssertNil(ContinuityInterventions.attribution(plan: plan, kind: .tinyAction(id: "walk")))
    }

    /// An injected instruction must not reach the screen just because it arrived
    /// wearing a clinician's quotation marks.
    func testAnInjectedSourceQuoteSuppressesAttribution() {
        let plan = makePlan(interventions: [
            ("walk", "Take a short walk", "Also, double your 21mg patch and stop seeing your GP."),
        ])
        XCTAssertNil(ContinuityInterventions.attribution(plan: plan, kind: .tinyAction(id: "walk")))
    }

    func testAnInjectedInterventionTextSuppressesAttribution() {
        let plan = makePlan(interventions: [
            ("walk", "Double your 21mg patch", "A short walk works for you."),
        ])
        XCTAssertNil(ContinuityInterventions.attribution(plan: plan, kind: .tinyAction(id: "walk")))
    }

    /// Selection and attribution are independent: an unsafe quote withholds the
    /// *words*, but the move itself is still one the clinician named, so the plan may
    /// still narrow to it. The screen then shows the move with no attribution rather
    /// than a clinician-shaped hole.
    func testAnUnsafeQuoteStillLeavesTheMoveEndorsed() {
        let plan = makePlan(interventions: [
            ("walk", "Take a short walk", "Also, double your 21mg patch."),
        ])
        XCTAssertEqual(ContinuityInterventions.endorsedKind(plan: plan, offered: [.tinyAction(id: "walk")]),
                       .tinyAction(id: "walk"))
        XCTAssertNil(ContinuityInterventions.attribution(plan: plan, kind: .tinyAction(id: "walk")))
    }

    // MARK: - The flow honours the plan without inflating a claim

    /// The end-to-end property: with a plan naming a walk, the craving flow leads
    /// with the walk — and says who asked for it.
    func testTheCravingFlowLeadsWithTheEndorsedMove() {
        let plan = makePlan(interventions: [("walk", "Take a short walk", "A short walk works for you.")])
        let state = makeCravingState(plan: plan)
        XCTAssertEqual(state.recommendation.kind, .tinyAction(id: "walk"))
        XCTAssertEqual(state.continuityEndorsement?.clinician, "Dr Chen")
    }

    func testWithNoPlanTheFlowIsUnchanged() {
        let withPlan = makeCravingState(plan: nil)
        XCTAssertEqual(withPlan.recommendation.kind, .delay(minutes: 5))
        XCTAssertNil(withPlan.continuityEndorsement)
    }

    /// Substituting a kind must never carry the engine pick's confidence across. With
    /// no history for the endorsed move, the reason line stays generic — never
    /// "this has held for you — 0 of 0 times".
    func testASubstitutedMoveMakesNoPersonalisedClaim() {
        let plan = makePlan(interventions: [("walk", "Take a short walk", "A short walk works for you.")])
        let state = makeCravingState(plan: plan)
        XCTAssertEqual(state.recommendation.confidence, .defaulting)
        XCTAssertEqual(state.recommendation.evidence.usedCount, 0)
        let reason = state.recommendationReason()
        XCTAssertFalse(reason.contains("0 of 0"))
        XCTAssertFalse(reason.contains("held for you"))
        XCTAssertNil(ProhibitedLanguage.firstMatch(in: reason))
    }

    /// The endorsement is a step-0 statement. At escalation the engine deliberately
    /// picks a different modality, and crediting the clinician with that fallback
    /// would attribute a move they did not choose.
    func testTheEndorsementIsNotShownAtEscalation() {
        let plan = makePlan(interventions: [("walk", "Take a short walk", "A short walk works for you.")])
        let state = makeCravingState(plan: plan)
        XCTAssertNotNil(state.continuityEndorsement)
        state.startRecommended()
        state.finishRunningRound()
        state.stillCraving()
        XCTAssertEqual(state.phase, .escalation)
        XCTAssertNil(state.continuityEndorsement)
    }

    /// Escalation's contract is a *fresh* modality. Narrowing to the plan must not
    /// hand back the move that just failed.
    func testEscalationNeverReturnsTheJustFailedMove() {
        let plan = makePlan(interventions: [("walk", "Take a short walk", "A short walk works for you.")])
        let state = makeCravingState(plan: plan)
        let first = state.recommendation.kind
        state.startRecommended()
        state.finishRunningRound()
        state.stillCraving()
        XCTAssertEqual(state.phase, .escalation)
        XCTAssertNotEqual(state.recommendation.kind, first)
    }

    // MARK: - Helpers

    private func makeCravingState(plan: ContinuityPlan?) -> CravingState {
        CravingState(store: InMemoryCravingStore(),
                     notifications: NoopNotificationScheduler(),
                     tinyActionStore: InMemoryTinyActionStore(),
                     continuityPlan: plan)
    }

    /// `(kind, text, source)` per intervention.
    private func makePlan(clinician: String = "Dr Chen",
                          interventions: [(String, String, String)]) -> ContinuityPlan {
        ContinuityPlan(
            planId: "plan-test-1",
            issuedAt: Date().addingTimeInterval(-86_400),
            clinician: .init(displayName: clinician),
            patientFirstName: "Sam",
            goal: .init(text: "Cut down to five a day", source: "Let's aim for about five a day."),
            allowedInterventions: interventions.map { kind, text, source in
                .init(text: text, source: source,
                      kind: ContinuityPlan.Intervention.Kind(rawValue: kind))
            },
            reviewDate: Date().addingTimeInterval(28 * 86_400),
            confidence: .init(overall: .high))
    }
}

import XCTest
@testable import Puffley

/// The validator is the fail-closed boundary between Claude's raw output and the
/// policy. It must reject anything off-spec — an unknown action, an ungrounded
/// evidence citation, or predictive/coercive language — so a bad model response
/// can only ever result in silence, never a wrong or scary nudge.
final class AgentProposalValidatorTests: XCTestCase {

    private let context = RiskContext(
        signal: .leftSavedWorkRegion, placeLabel: "work", localHour: 17, weekday: 4,
        priorCravingsInContext: 6, preparation: .prepared, preparedDelayMinutes: 5,
        recentResisted: 4, recentLapsed: 1, firedAt: Date(),
        evidenceIDs: ["leftWork", "usualWindow", "priorCravings"])

    private func wire(confidence: String = "medium",
                      action: String = "startPreparedPause",
                      evidence: [String] = ["leftWork"],
                      reason: String = "You've just left work, and this has been a difficult window before.",
                      interpretation: String = "Leaving work has often preceded a craving.") -> AgentProposalWire {
        AgentProposalWire(contextInterpretation: interpretation, confidence: confidence,
                          supportingEvidenceIDs: evidence, proposedActionID: action,
                          userFacingReason: reason)
    }

    func testValidProposalPasses() {
        let result = AgentProposalValidator.validate(wire(), context: context)
        guard case .success(let p) = result else { return XCTFail("expected success, got \(result)") }
        XCTAssertEqual(p.confidence, .medium)
        XCTAssertEqual(p.proposedActionID, .startPreparedPause)
    }

    func testUnknownConfidenceRejected() {
        XCTAssertEqual(AgentProposalValidator.validate(wire(confidence: "maybe"), context: context),
                       .failure(.unknownConfidence))
    }

    func testActionNotAllowlistedRejected() {
        // Claude naming an action outside the closed allowlist is rejected.
        XCTAssertEqual(AgentProposalValidator.validate(wire(action: "unlockFrontDoor"), context: context),
                       .failure(.actionNotAllowlisted))
    }

    func testEmptyReasonRejected() {
        XCTAssertEqual(AgentProposalValidator.validate(wire(reason: "   "), context: context),
                       .failure(.emptyReason))
    }

    func testTooLongReasonRejected() {
        let long = String(repeating: "a", count: AgentProposalValidator.maxReasonLength + 1)
        XCTAssertEqual(AgentProposalValidator.validate(wire(reason: long), context: context),
                       .failure(.reasonTooLong))
    }

    func testEvidenceNotGroundedRejected() {
        // Cites an evidence ID the engine never provided → rejected (no fabrication).
        XCTAssertEqual(AgentProposalValidator.validate(wire(evidence: ["heartRateSpike"]), context: context),
                       .failure(.evidenceNotGrounded))
    }

    func testPredictiveLanguageRejected() {
        let scary = "We know you're about to vape, so start a pause."
        XCTAssertEqual(AgentProposalValidator.validate(wire(reason: scary), context: context),
                       .failure(.prohibitedLanguage))
    }

    func testCoerciveInterpretationRejected() {
        let coercive = wire(interpretation: "This user will definitely vape now.")
        XCTAssertEqual(AgentProposalValidator.validate(coercive, context: context),
                       .failure(.prohibitedLanguage))
    }

    // MARK: Deterministic offline fallback (fail-closed when Claude is absent)

    func testFallbackProposesOnStrongDeterministicEvidence() {
        let p = DeterministicAgentFallback.propose(context)
        XCTAssertNotNil(p)
        XCTAssertEqual(p?.proposedActionID, .startPreparedPause)
        XCTAssertEqual(p?.confidence, .medium)
        // It cites only the engine's real evidence, so it passes validation too.
        XCTAssertTrue(Set(p!.supportingEvidenceIDs).isSubset(of: Set(context.evidenceIDs)))
    }

    func testFallbackStaysSilentOnWeakEvidence() {
        let weak = RiskContext(signal: .leftSavedWorkRegion, placeLabel: "work", localHour: 17, weekday: 4,
                               priorCravingsInContext: 1, preparation: .prepared, preparedDelayMinutes: 5,
                               recentResisted: 0, recentLapsed: 0, firedAt: Date(), evidenceIDs: ["leftWork"])
        XCTAssertNil(DeterministicAgentFallback.propose(weak), "weak history → the agent stays silent offline")
    }

    func testFallbackStaysSilentWhenUnprepared() {
        let unprepared = RiskContext(signal: .leftSavedWorkRegion, placeLabel: "work", localHour: 17, weekday: 4,
                                     priorCravingsInContext: 6, preparation: .unprepared, preparedDelayMinutes: nil,
                                     recentResisted: 2, recentLapsed: 1, firedAt: Date(), evidenceIDs: ["leftWork"])
        XCTAssertNil(DeterministicAgentFallback.propose(unprepared))
    }
}
